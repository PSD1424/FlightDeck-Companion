param(
    [Parameter(Mandatory = $true)]
    [string]$SourcePath
)

$ErrorActionPreference = 'Stop'
if (-not (Test-Path -LiteralPath $SourcePath)) {
    throw "C# source file not found: $SourcePath"
}
$text = [System.IO.File]::ReadAllText($SourcePath)
$newline = [System.Environment]::NewLine

# Add framework namespaces required by the desktop navigation-data bridge.
$usingOriginal = "using System.IO;" + $newline
$usingUpdated = "using System.IO;" + $newline + "using System.Threading.Tasks;" + $newline + "using System.Threading;" + $newline + "using System.Net.Http;" + $newline + "using System.Net;" + $newline + "using System.Globalization;" + $newline
if (-not $text.Contains("using System.Net.Http;")) {
    if (-not $text.Contains($usingOriginal)) { throw "Could not find using directives insertion point." }
    $text = $text.Replace($usingOriginal, $usingUpdated)
}

$bridgeFields = @'
    // AviationWeather.gov navigation data is fetched by the desktop host because its API
    // does not currently permit browser cross-origin requests.
    private static readonly HttpClient NavDataHttp = CreateNavDataHttpClient();
    private static readonly SemaphoreSlim NavDataRequestGate = new(1, 1);
    private static DateTime NavDataNextRequestUtc = DateTime.MinValue;
    private static DateTime NavDataBlockedUntilUtc = DateTime.MinValue;
    private readonly Dictionary<string, NavDataCacheEntry> navDataMemoryCache = new(StringComparer.Ordinal);
    private sealed record NavDataCacheEntry(DateTime FetchedAtUtc, string NavaidsJson, string FixesJson);
    private sealed class NavDataHttpException : Exception
    {
        public int StatusCode { get; }
        public int RetryAfterSeconds { get; }
        public NavDataHttpException(string message, int statusCode, int retryAfterSeconds = 0) : base(message)
        { StatusCode = statusCode; RetryAfterSeconds = retryAfterSeconds; }
    }
    private static HttpClient CreateNavDataHttpClient()
    {
        var client = new HttpClient { Timeout = TimeSpan.FromSeconds(18) };
        client.DefaultRequestHeaders.UserAgent.ParseAdd("FlightDeckCompanion/1.0 (MSFS 2020 desktop EFB)");
        client.DefaultRequestHeaders.Accept.ParseAdd("application/json");
        return client;
    }

'@
$anchor = "private DateTime nextConnect = DateTime.MinValue;"
if (-not $text.Contains("private static readonly HttpClient NavDataHttp")) {
    if (-not $text.Contains($anchor)) { throw "Could not find MainForm bridge insertion point." }
    $text = $text.Replace($anchor, $anchor + $newline + $newline + $bridgeFields.TrimEnd())
}

$newHandler = @'
browser.CoreWebView2.WebMessageReceived += async (_, e) =>
            {
                string navRequestId = string.Empty;
                try
                {
                    using var message = JsonDocument.Parse(e.WebMessageAsJson);
                    var root = message.RootElement;
                    if (root.TryGetProperty("littleNavmap", out var lnmValue))
                    {
                        var value = lnmValue.GetString();
                        if (value is "DISABLED" or "CHECKING" or "CONNECTED" or "UNAVAILABLE") littleNavmap = value;
                    }
                    if (root.TryGetProperty("type", out var typeValue) && typeValue.GetString() == "fd-navdata-bridge-probe")
                    {
                        await browser.CoreWebView2.ExecuteScriptAsync("window.__fdSetNavDataBridgeReady && window.__fdSetNavDataBridgeReady(true);");
                        return;
                    }
                    if (root.TryGetProperty("type", out typeValue) && typeValue.GetString() == "fd-navdata-request" &&
                        root.TryGetProperty("requestId", out var requestValue) && root.TryGetProperty("bbox", out var bbox))
                    {
                        string requestId = requestValue.GetString() ?? string.Empty;
                        navRequestId = requestId;
                        double south = bbox.GetProperty("south").GetDouble();
                        double west = bbox.GetProperty("west").GetDouble();
                        double north = bbox.GetProperty("north").GetDouble();
                        double east = bbox.GetProperty("east").GetDouble();
                        await HandleNavDataRequestAsync(requestId, south, west, north, east);
                    }
                }
                catch (Exception ex)
                {
                    if (!string.IsNullOrWhiteSpace(navRequestId))
                    {
                        try { await SendNavDataResponseAsync(navRequestId, false, "[]", "[]", "Desktop navigation-data bridge error: " + ex.Message, 500, 0); }
                        catch { }
                    }
                    else { System.Diagnostics.Debug.WriteLine("WebView2 message handler error: " + ex); }
                }
            };
'@
$handlerPattern = '(?s)browser\.CoreWebView2\.WebMessageReceived \+= \(_, e\) =>\s*\{.*?\n\s*\};'
$handlerMatch = [regex]::Match($text, $handlerPattern)
if (-not $handlerMatch.Success) { throw "Could not find the original WebView2 message handler to patch." }
$text = $text.Substring(0, $handlerMatch.Index) + $newHandler + $text.Substring($handlerMatch.Index + $handlerMatch.Length)

$newNavigationCompleted = @'
browser.CoreWebView2.NavigationCompleted += async delegate(object? _, CoreWebView2NavigationCompletedEventArgs args)
                {
                    if (!args.IsSuccess)
                    {
                        ((Control)status).Text = "MAP LOAD FAILED: " + args.WebErrorStatus;
                        try
                        {
                            File.WriteAllText(Path.Combine(AppContext.BaseDirectory, "startup-error.txt"), "WebView2 navigation failed: " + args.WebErrorStatus);
                        }
                        catch
                        {
                        }
                    }
                    else
                    {
                        await browser.CoreWebView2.ExecuteScriptAsync("window.__fdSetNavDataBridgeReady && window.__fdSetNavDataBridgeReady(true);");
                    }
                };
'@
$navigationPattern = '(?s)browser\.CoreWebView2\.NavigationCompleted \+= delegate\(object\? _, CoreWebView2NavigationCompletedEventArgs args\)\s*\{.*?\n\s*\};'
$navigationMatch = [regex]::Match($text, $navigationPattern)
if (-not $navigationMatch.Success) { throw "Could not find NavigationCompleted handler to patch." }
$text = $text.Substring(0, $navigationMatch.Index) + $newNavigationCompleted + $text.Substring($navigationMatch.Index + $navigationMatch.Length)

$navMethods = @'
    private async Task HandleNavDataRequestAsync(string requestId, double south, double west, double north, double east)
    {
        if (string.IsNullOrWhiteSpace(requestId) || requestId.Length > 100 ||
            !double.IsFinite(south) || !double.IsFinite(west) || !double.IsFinite(north) || !double.IsFinite(east) ||
            south < -90 || north > 90 || west < -180 || east > 180 || south >= north || west >= east ||
            (north - south) > 15.5 || (east - west) > 25.5)
        {
            await SendNavDataResponseAsync(requestId, false, "[]", "[]", "Invalid or oversized navigation-data bounding box.", 400, 0);
            return;
        }

        string bbox = string.Join(",", new[] { south, west, north, east }.Select(v => v.ToString("0.000", CultureInfo.InvariantCulture)));
        string cacheKey = bbox;
        if (navDataMemoryCache.TryGetValue(cacheKey, out var cached) && DateTime.UtcNow - cached.FetchedAtUtc < TimeSpan.FromHours(12))
        {
            await SendNavDataResponseAsync(requestId, true, cached.NavaidsJson, cached.FixesJson, null, 200, 0);
            return;
        }

        try
        {
            if (DateTime.UtcNow < NavDataBlockedUntilUtc)
            {
                int wait = Math.Max(1, (int)Math.Ceiling((NavDataBlockedUntilUtc - DateTime.UtcNow).TotalSeconds));
                throw new NavDataHttpException("AviationWeather.gov request cooldown is active. Try again in " + wait + " seconds.", 429, wait);
            }

            string navaids = await FetchNavDataProductAsync("navaid", bbox);
            string fixes = await FetchNavDataProductAsync("fix", bbox);
            navDataMemoryCache[cacheKey] = new NavDataCacheEntry(DateTime.UtcNow, navaids, fixes);
            if (navDataMemoryCache.Count > 100)
            {
                foreach (var key in navDataMemoryCache.OrderBy(p => p.Value.FetchedAtUtc).Take(navDataMemoryCache.Count - 80).Select(p => p.Key).ToArray()) navDataMemoryCache.Remove(key);
            }
            await SendNavDataResponseAsync(requestId, true, navaids, fixes, null, 200, 0);
        }
        catch (NavDataHttpException ex)
        {
            if (ex.StatusCode == 429 && ex.RetryAfterSeconds > 0) NavDataBlockedUntilUtc = DateTime.UtcNow.AddSeconds(ex.RetryAfterSeconds);
            await SendNavDataResponseAsync(requestId, false, "[]", "[]", ex.Message, ex.StatusCode, ex.RetryAfterSeconds);
        }
        catch (TaskCanceledException)
        {
            await SendNavDataResponseAsync(requestId, false, "[]", "[]", "AviationWeather.gov request timed out.", 504, 0);
        }
        catch (Exception ex)
        {
            await SendNavDataResponseAsync(requestId, false, "[]", "[]", "Navigation-data request failed: " + ex.Message, 0, 0);
        }
    }

    private static async Task<string> FetchNavDataProductAsync(string product, string bbox)
    {
        await NavDataRequestGate.WaitAsync();
        try
        {
            if (DateTime.UtcNow < NavDataBlockedUntilUtc)
            {
                int wait = Math.Max(1, (int)Math.Ceiling((NavDataBlockedUntilUtc - DateTime.UtcNow).TotalSeconds));
                throw new NavDataHttpException("AviationWeather.gov cooldown is active for " + wait + " seconds.", 429, wait);
            }
            TimeSpan pause = NavDataNextRequestUtc - DateTime.UtcNow;
            if (pause > TimeSpan.Zero) await Task.Delay(pause);
            // 2.5 seconds between endpoint calls keeps this well below the documented 100/minute cap.
            NavDataNextRequestUtc = DateTime.UtcNow.AddSeconds(2.5);
            string url = "https://aviationweather.gov/api/data/" + product + "?bbox=" + Uri.EscapeDataString(bbox) + "&format=json";
            using var response = await NavDataHttp.GetAsync(url);
            if (response.StatusCode == HttpStatusCode.NoContent) return "[]";
            if (response.StatusCode == (HttpStatusCode)429)
            {
                int retry = 60;
                if (response.Headers.RetryAfter?.Delta is TimeSpan delta) retry = Math.Max(1, (int)Math.Ceiling(delta.TotalSeconds));
                else if (response.Headers.RetryAfter?.Date is DateTimeOffset date) retry = Math.Max(1, (int)Math.Ceiling((date - DateTimeOffset.UtcNow).TotalSeconds));
                NavDataBlockedUntilUtc = DateTime.UtcNow.AddSeconds(retry);
                throw new NavDataHttpException("AviationWeather.gov returned HTTP 429. Requests paused for " + retry + " seconds.", 429, retry);
            }
            if (!response.IsSuccessStatusCode)
                throw new NavDataHttpException("AviationWeather.gov returned HTTP " + (int)response.StatusCode + ".", (int)response.StatusCode);
            string body = await response.Content.ReadAsStringAsync();
            using var document = JsonDocument.Parse(body);
            if (document.RootElement.ValueKind != JsonValueKind.Array)
                throw new NavDataHttpException("AviationWeather.gov returned an unexpected JSON response.", 502);
            return body;
        }
        finally { NavDataRequestGate.Release(); }
    }

    private async Task SendNavDataResponseAsync(string requestId, bool ok, string navaidsJson, string fixesJson, string? error, int statusCode, int retryAfterSeconds)
    {
        if (browser.CoreWebView2 == null) return;
        try
        {
            JsonElement navaids, fixes;
            using (var doc = JsonDocument.Parse(string.IsNullOrWhiteSpace(navaidsJson) ? "[]" : navaidsJson)) navaids = doc.RootElement.Clone();
            using (var doc = JsonDocument.Parse(string.IsNullOrWhiteSpace(fixesJson) ? "[]" : fixesJson)) fixes = doc.RootElement.Clone();
            var payload = new { requestId, ok, navaids, fixes, error, statusCode, retryAfterSeconds };
            string json = JsonSerializer.Serialize(payload);
            await browser.CoreWebView2.ExecuteScriptAsync("window.__fdHandleNavDataResponse && window.__fdHandleNavDataResponse(" + json + ");");
        }
        catch (Exception) { }
    }

'@
if (-not $text.Contains("private async Task HandleNavDataRequestAsync")) {
    $anchorText = "private void RefreshStatus()"
    $insertIndex = $text.IndexOf($anchorText)
    if ($insertIndex -lt 0) { throw "Could not find RefreshStatus insertion point." }
    $text = $text.Insert($insertIndex, $navMethods)
}

$required = @(
    "fd-navdata-bridge-probe",
    "fd-navdata-request",
    "HandleNavDataRequestAsync",
    "FetchNavDataProductAsync",
    "__fdHandleNavDataResponse"
)
foreach ($needle in $required) {
    if (-not $text.Contains($needle)) { throw "Patched source is missing expected bridge member: $needle" }
}

[System.IO.File]::WriteAllText($SourcePath, $text, [System.Text.UTF8Encoding]::new($false))
Write-Host "Patched desktop host with the AviationWeather.gov WebView2 bridge." -ForegroundColor Green
