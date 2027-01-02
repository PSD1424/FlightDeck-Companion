param(
    [Parameter(Mandatory = $true)]
    [string]$SourcePath
)
$ErrorActionPreference = 'Stop'
if (-not (Test-Path -LiteralPath $SourcePath)) { throw "Source file not found: $SourcePath" }
$text = [System.IO.File]::ReadAllText($SourcePath)
$nl = [System.Environment]::NewLine
$tab = [string][char]9

$start = $text.IndexOf("internal static class Program")
$end = $text.IndexOf("internal sealed class MainForm")
if ($start -lt 0 -or $end -le $start) { throw "Could not locate Program class boundaries." }

$programBlock = @'
internal static class Program
{
    private static readonly string LogDirectory = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
        "FlightDeckCompanion", "Logs");
    private static readonly string LogFile = Path.Combine(LogDirectory, "startup.log");

    [STAThread]
    private static void Main()
    {
        try
        {
            WriteStartupLog("===== FlightDeck Companion starting =====");
            WriteStartupLog("Base directory: " + AppContext.BaseDirectory);
            WriteStartupLog("Runtime: " + Environment.Version);
            Application.ThreadException += (_, e) =>
            {
                WriteStartupLog("UI THREAD EXCEPTION: " + e.Exception);
                ShowStartupError(e.Exception);
            };
            AppDomain.CurrentDomain.UnhandledException += (_, e) =>
            {
                WriteStartupLog("UNHANDLED EXCEPTION: " + (e.ExceptionObject?.ToString() ?? "unknown"));
            };
            TaskScheduler.UnobservedTaskException += (_, e) =>
            {
                WriteStartupLog("UNOBSERVED TASK EXCEPTION: " + e.Exception);
                e.SetObserved();
            };

            Application.SetHighDpiMode(HighDpiMode.PerMonitorV2);
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            Application.Run(new MainForm());
            WriteStartupLog("Application closed normally.");
        }
        catch (Exception ex)
        {
            WriteStartupLog("FATAL STARTUP EXCEPTION: " + ex);
            ShowStartupError(ex);
        }
    }

    internal static void WriteStartupLog(string message)
    {
        try
        {
            Directory.CreateDirectory(LogDirectory);
            File.AppendAllText(LogFile,
                DateTime.Now.ToString("O") + "  " + message + Environment.NewLine);
        }
        catch { }
    }

    private static void ShowStartupError(Exception ex)
    {
        try
        {
            MessageBox.Show(
                "FlightDeck Companion could not start correctly.\n\n" + ex.Message +
                "\n\nA detailed log was saved to:\n" + LogFile,
                "FlightDeck Companion - Startup Error",
                MessageBoxButtons.OK, MessageBoxIcon.Error);
        }
        catch { }
    }
}
'@

$text = $text.Substring(0, $start) + $programBlock + $nl + $text.Substring($end)

$replacements = @(
    @{
        Old = 'CoreWebView2Environment environment = await CoreWebView2Environment.CreateAsync(null, text);'
        New = 'Program.WriteStartupLog("Creating WebView2 environment in " + text);' + $nl + $tab + $tab + $tab + 'CoreWebView2Environment environment = await CoreWebView2Environment.CreateAsync(null, text);'
    },
    @{
        Old = 'await browser.EnsureCoreWebView2Async(environment);'
        New = 'await browser.EnsureCoreWebView2Async(environment);' + $nl + $tab + $tab + $tab + 'Program.WriteStartupLog("WebView2 initialised.");'
    },
    @{
        Old = 'browser.CoreWebView2.Navigate(new Uri(page).AbsoluteUri);'
        New = 'Program.WriteStartupLog("Navigating to EFB page: " + page);' + $nl + $tab + $tab + $tab + $tab + 'browser.CoreWebView2.Navigate(new Uri(page).AbsoluteUri);'
    }
)
foreach ($item in $replacements) {
    if (-not $text.Contains($item.Old)) { throw "Expected source statement not found: $($item.Old)" }
    $text = $text.Replace($item.Old, $item.New)
}

$navFail = '((Control)status).Text = "MAP VIEW FAILED: " + ex.Message;'
if (-not $text.Contains($navFail)) { throw "Could not find WebView2 failure status statement." }
$text = $text.Replace($navFail, 'Program.WriteStartupLog("WEBVIEW2 INITIALISATION FAILED: " + ex);' + $nl + $tab + $tab + $tab + $navFail)

[System.IO.File]::WriteAllText($SourcePath, $text, [System.Text.UTF8Encoding]::new($false))
Write-Host "Added startup logging and visible startup exception reporting." -ForegroundColor Green
