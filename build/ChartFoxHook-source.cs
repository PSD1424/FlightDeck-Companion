// ChartFox sign-in and chart requests, running inside FlightDeck Companion.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Net;
using System.Net.Http;
using System.Net.Sockets;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;

internal static class StartupHook
{
    public static void Initialize()
    {
        try { ChartFox.Start(); }
        catch (Exception e) { Debug.WriteLine(e); }
    }
}

internal static class ChartFox
{
    const string ClientId = "01a2d2d6-0ee6-7353-918b-5832c7d3bea5";
    const string Redirect = "http://127.0.0.1:43821/oauth/callback";
    const string Scopes = "airports:view charts:index charts:view charts:files charts:view_source_url";
    static readonly string TestBase = Environment.GetEnvironmentVariable("CHARTFOX_BASE");
    static readonly string Base = TestBase ?? "https://api.chartfox.org";
    static readonly string Store = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData, Environment.SpecialFolderOption.Create), "FlightDeck", "chartfox.token");
    static readonly HttpClient Http = new() { Timeout = TimeSpan.FromSeconds(30) };
    static readonly SemaphoreSlim TokenLock = new(1, 1);
    static string key, state, verifier, lastError = "";
    static Token token;
    record Token(string Access, string Refresh, DateTime Expires);

    public static void Start()
    {
        var listener = new TcpListener(IPAddress.Loopback, 43821);
        try { listener.Start(); } catch (SocketException) { return; }
        key = Random();
        File.WriteAllText(Path.Combine(AppContext.BaseDirectory, "web", "chartfox-key.js"), $"window.FD_CF_KEY='{key}';");
        token = Load();
        new Thread(() =>
        {
            while (true)
            {
                var client = listener.AcceptTcpClient();
                _ = Task.Run(() => Handle(client));
            }
        }) { IsBackground = true, Name = "ChartFox" }.Start();
    }

    static string B64(byte[] b) => Convert.ToBase64String(b).TrimEnd('=').Replace('+', '-').Replace('/', '_');
    static string Random() => B64(RandomNumberGenerator.GetBytes(32));
    static string Json(object o) => JsonSerializer.Serialize(o);

    static async Task Handle(TcpClient client)
    {
        using var _ = client;
        var stream = client.GetStream();
        try
        {
            using var limit = new CancellationTokenSource(TimeSpan.FromSeconds(5));
            var reader = new StreamReader(stream);
            var line = await reader.ReadLineAsync(limit.Token) ?? "";
            while (!string.IsNullOrEmpty(await reader.ReadLineAsync(limit.Token))) { }
            var m = Regex.Match(line, @"^GET (\S+) HTTP");
            if (!m.Success) { await Reply(stream, 405, "{}"); return; }
            var url = new Uri("http://127.0.0.1:43821" + m.Groups[1].Value);
            var q = new Dictionary<string, string>();
            foreach (var pair in url.Query.TrimStart('?').Split('&'))
            {
                var p = pair.Split('=', 2);
                if (p[0] != "") q[p[0]] = p.Length > 1 ? Uri.UnescapeDataString(p[1].Replace("+", " ")) : "";
            }
            string Get(string name) => q.GetValueOrDefault(name, "");
            var path = url.AbsolutePath;

            if (path == "/oauth/callback")
            {
                var message = "Sign-in failed. Go back to FlightDeck and try again.";
                if (state != null && Get("state") == state)
                {
                    state = null;
                    try
                    {
                        if (Get("code") == "") throw new Exception("ChartFox said: " + Get("error") + " " + Get("error_description"));
                        await RequestToken(new() { ["grant_type"] = "authorization_code", ["client_id"] = ClientId, ["redirect_uri"] = Redirect, ["code"] = Get("code"), ["code_verifier"] = verifier }, "");
                        message = "Connected. You can close this tab and go back to FlightDeck."; lastError = "";
                    }
                    catch (Exception e) { lastError = e.Message; }
                }
                await Reply(stream, 200, "<meta charset=utf-8><body style='font:18px sans-serif;padding:40px'>" + message, "text/html; charset=utf-8");
            }
            else if (Get("k") != key) await Reply(stream, 403, Json(new { error = "wrong key" }));
            else if (path == "/cf/status") await Reply(stream, 200, Json(new { connected = await Access() != null, error = lastError }));
            else if (path == "/cf/login")
            {
                state = Random(); verifier = Random(); lastError = "";
                var challenge = B64(SHA256.HashData(Encoding.ASCII.GetBytes(verifier)));
                var auth = $"{Base}/oauth/authorize?response_type=code&client_id={ClientId}&redirect_uri={Uri.EscapeDataString(Redirect)}&scope={Uri.EscapeDataString(Scopes)}&state={state}&code_challenge={challenge}&code_challenge_method=S256";
                if (TestBase != null) await Reply(stream, 200, Json(new { url = auth }));
                else { Process.Start(new ProcessStartInfo(auth) { UseShellExecute = true }); await Reply(stream, 200, "{}"); }
            }
            else if (path == "/cf/logout")
            {
                token = null; if (File.Exists(Store)) File.Delete(Store);
                await Reply(stream, 200, "{}");
            }
            else if (path == "/cf/api" && Regex.IsMatch(Get("path"), @"^/v2/(airports/[A-Z0-9]{3,4}(/charts\?page=\d+)?|charts/[A-Za-z0-9-]+)$"))
            {
                var access = await Access();
                if (access == null) { await Reply(stream, 401, Json(new { error = "not connected" })); return; }
                var req = new HttpRequestMessage(HttpMethod.Get, Base + Get("path"));
                req.Headers.Add("Authorization", "Bearer " + access);
                req.Headers.Add("Accept", "application/json");
                await Forward(stream, req);
            }
            else if (path == "/cf/file" && (Get("url").StartsWith("https://") || (TestBase != null && Get("url").StartsWith(TestBase))))
                await Forward(stream, new HttpRequestMessage(HttpMethod.Get, Get("url")));
            else await Reply(stream, 404, "{}");
        }
        catch (Exception e)
        {
            try { await Reply(stream, 502, Json(new { error = e.Message })); } catch { }
        }
    }

    static async Task Forward(Stream stream, HttpRequestMessage req)
    {
        using var r = await Http.SendAsync(req);
        var body = await r.Content.ReadAsByteArrayAsync();
        if (!r.IsSuccessStatusCode) await Reply(stream, (int)r.StatusCode, Json(new { error = "ChartFox answered " + (int)r.StatusCode, retryAfter = r.Headers.RetryAfter?.Delta?.TotalSeconds }));
        else await Reply(stream, 200, body, r.Content.Headers.ContentType?.ToString() ?? "application/octet-stream");
    }

    static Task Reply(Stream s, int code, string text, string type = "application/json") => Reply(s, code, Encoding.UTF8.GetBytes(text), type);
    static async Task Reply(Stream s, int code, byte[] body, string type)
    {
        var head = $"HTTP/1.1 {code} OK\r\nContent-Type: {type}\r\nContent-Length: {body.Length}\r\nAccess-Control-Allow-Origin: *\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n";
        await s.WriteAsync(Encoding.ASCII.GetBytes(head));
        await s.WriteAsync(body);
    }

    static async Task RequestToken(Dictionary<string, string> form, string oldRefresh)
    {
        using var r = await Http.PostAsync(Base + "/oauth/token", new FormUrlEncodedContent(form));
        var text = await r.Content.ReadAsStringAsync();
        if (!r.IsSuccessStatusCode) throw new Exception("ChartFox refused the sign-in (" + (int)r.StatusCode + ")");
        var j = JsonDocument.Parse(text).RootElement;
        var refresh = j.TryGetProperty("refresh_token", out var rt) ? rt.GetString() : oldRefresh;
        token = new Token(j.GetProperty("access_token").GetString(), refresh, DateTime.UtcNow.AddSeconds(j.GetProperty("expires_in").GetInt32()));
        Save(token);
    }

    static async Task<string> Access()
    {
        await TokenLock.WaitAsync();
        try
        {
            if (token == null) return null;
            if (token.Expires > DateTime.UtcNow.AddMinutes(1)) return token.Access;
            var old = token.Refresh;
            try { await RequestToken(new() { ["grant_type"] = "refresh_token", ["client_id"] = ClientId, ["refresh_token"] = old }, old); }
            catch (HttpRequestException) { return null; }
            catch { token = null; File.Delete(Store); return null; }
            return token.Access;
        }
        finally { TokenLock.Release(); }
    }

    static void Save(Token t)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(Store));
        File.WriteAllBytes(Store, Protect(JsonSerializer.SerializeToUtf8Bytes(t), true));
    }
    static Token Load()
    {
        try { return JsonSerializer.Deserialize<Token>(Protect(File.ReadAllBytes(Store), false)); }
        catch { return null; }
    }

    [StructLayout(LayoutKind.Sequential)] struct Blob { public int Size; public IntPtr Data; }
    [DllImport("crypt32.dll", SetLastError = true)] static extern bool CryptProtectData(ref Blob input, string name, IntPtr entropy, IntPtr reserved, IntPtr prompt, int flags, out Blob output);
    [DllImport("crypt32.dll", SetLastError = true)] static extern bool CryptUnprotectData(ref Blob input, IntPtr name, IntPtr entropy, IntPtr reserved, IntPtr prompt, int flags, out Blob output);
    [DllImport("kernel32.dll")] static extern IntPtr LocalFree(IntPtr p);

    static byte[] Protect(byte[] data, bool encrypt)
    {
        if (!OperatingSystem.IsWindows()) return data;
        var input = new Blob { Size = data.Length, Data = Marshal.AllocHGlobal(data.Length) };
        try
        {
            Marshal.Copy(data, 0, input.Data, data.Length);
            Blob output;
            var ok = encrypt
                ? CryptProtectData(ref input, null, IntPtr.Zero, IntPtr.Zero, IntPtr.Zero, 0, out output)
                : CryptUnprotectData(ref input, IntPtr.Zero, IntPtr.Zero, IntPtr.Zero, IntPtr.Zero, 0, out output);
            if (!ok) throw new CryptographicException(Marshal.GetLastWin32Error());
            var result = new byte[output.Size];
            Marshal.Copy(output.Data, result, 0, output.Size);
            LocalFree(output.Data);
            return result;
        }
        finally { Marshal.FreeHGlobal(input.Data); }
    }
}
