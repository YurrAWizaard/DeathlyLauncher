// DeathlyLauncher.exe - starts DeathlyLauncher.ps1 without any console window.
//
// A .bat always opens a terminal (on Windows 11 usually Windows Terminal, which
// ignores -WindowStyle Hidden), so this tiny Windows program starts PowerShell
// with CreateNoWindow instead. Build-Setup.ps1 compiles it here, and the setup
// file carries it to the player ready-built.
//
// It stays running, invisibly, until DeathlyLauncher closes, so that anything
// PowerShell reports on its error output (such as a script that fails to start)
// ends up in the log file instead of vanishing with the hidden window.
using System;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Text;
using System.Text.RegularExpressions;
using System.Windows.Forms;

internal static class Program
{
    // The same folder and daily file that DeathlyLauncher.ps1 writes to.
    private static readonly string LogDir = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), @"DeathlyLauncher\Logs");

    // Exit codes of a process ended from outside rather than by itself:
    // 0x40010004 (DBG_TERMINATE_PROCESS) and 0xC000013A (STATUS_CONTROL_C_EXIT).
    private const int ClosedByWindows = 0x40010004;
    private const int ClosedByControlC = unchecked((int)0xC000013A);

    [STAThread]
    private static void Main()
    {
        string folder = AppDomain.CurrentDomain.BaseDirectory;
        string script = Path.Combine(folder, "DeathlyLauncher.ps1");
        if (!File.Exists(script))
        {
            Fail("DeathlyLauncher.ps1 was not found next to DeathlyLauncher.exe:\n" + folder, Ctx("folder", folder), null);
            return;
        }

        string powershell = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System),
            @"WindowsPowerShell\v1.0\powershell.exe");
        var start = new ProcessStartInfo(powershell,
            "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File \"" + script + "\"");
        start.UseShellExecute = false;
        start.CreateNoWindow = true;
        start.WorkingDirectory = folder;
        start.RedirectStandardError = true;

        var errorText = new StringBuilder();
        string errors;
        int exitCode;
        try
        {
            // Neither is disposed: a game may still hold the error pipe, so the
            // reader can still be running when this returns, and this program
            // exits straight after anyway.
            var pipeClosed = new System.Threading.ManualResetEvent(false);
            var process = new Process();
            process.StartInfo = start;
            process.ErrorDataReceived += delegate(object sender, DataReceivedEventArgs e)
            {
                if (e.Data == null) { pipeClosed.Set(); return; }
                lock (errorText) { errorText.AppendLine(e.Data); }
            };
            process.Start();
            process.BeginErrorReadLine();
            // Waits for PowerShell itself, not for its error pipe to close: a
            // game started from the launcher can hold that pipe open for as
            // long as it runs. WaitForExit() with no timeout would wait for the
            // pipe too, so a timed wait is used.
            while (!process.WaitForExit(1000)) { }
            // The last lines may still be on their way.
            pipeClosed.WaitOne(2000);
            exitCode = process.ExitCode;
            lock (errorText) { errors = errorText.ToString(); }
        }
        catch (Exception e)
        {
            // Any error: this is the process boundary, and the full cause is logged
            // and shown rather than lost in a Windows crash dialog.
            Fail("Could not start PowerShell:\n" + e.Message, Ctx("powershell", powershell, "script", script), e);
            return;
        }

        string reported = errors.TrimEnd();
        if (exitCode == ClosedByWindows || exitCode == ClosedByControlC)
        {
            // Ended from outside, such as by Windows signing out or shutting down:
            // not a failure to run, so the player is not shown an error.
            Log("WARN", "DeathlyLauncher was closed from outside (exit code " + exitCode + "), for example by Windows signing out or shutting down.",
                Ctx("exitCode", exitCode, "stderr", reported), null);
        }
        else if (exitCode != 0)
        {
            // DeathlyLauncher.ps1 exits 0 even after its own crash handler has run,
            // so a non-zero code means PowerShell could not run it at all.
            Log("FATAL", "DeathlyLauncher.ps1 could not run (exit code " + exitCode + ").",
                Ctx("exitCode", exitCode, "stderr", reported), null);
            MessageBox.Show("DeathlyLauncher could not start or stopped unexpectedly.\n\nThe details were saved in:\n" + LogDir,
                "DeathlyLauncher", MessageBoxButtons.OK, MessageBoxIcon.Error);
        }
        else if (reported.Length > 0)
        {
            // It ran and closed normally, but something wrote to the error stream on
            // the way: DeathlyLauncher.ps1 when it cannot write its own log, or a
            // game's Steam library.
            Log("WARN", "PowerShell wrote to its error stream while DeathlyLauncher ran.",
                Ctx("exitCode", exitCode, "stderr", reported), null);
        }
    }

    // DeathlyLauncher cannot start at all: logged as FATAL and shown to the player.
    private static void Fail(string message, string context, Exception error)
    {
        Log("FATAL", message, context, error);
        MessageBox.Show(message + "\n\nThis was also saved in:\n" + LogDir,
            "DeathlyLauncher", MessageBoxButtons.OK, MessageBoxIcon.Error);
    }

    // Into the same daily file DeathlyLauncher.ps1 writes.
    private static void Log(string level, string message, string context, Exception error)
    {
        AppendLine(Path.Combine(LogDir, "DeathlyLauncher-" + DateTime.Now.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture) + ".log"),
            EventLine("DeathlyLauncher.exe", level, message, context, error));
    }

    // The Windows user folder is written as %USERPROFILE%, as DeathlyLauncher.ps1 does.
    private static string Mask(string text)
    {
        if (string.IsNullOrEmpty(text)) { return text; }
        string profile = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
        if (profile.Length == 0) { return text; }
        return Regex.Replace(text, Regex.Escape(profile), "%USERPROFILE%", RegexOptions.IgnoreCase);
    }
    // Context as a JSON object from key, value pairs. Numbers and booleans stay
    // numbers and booleans; anything else becomes a masked string.
    internal static string Ctx(params object[] pairs)
    {
        var sb = new StringBuilder("{");
        for (int i = 0; i + 1 < pairs.Length; i += 2)
        {
            if (i > 0) { sb.Append(','); }
            sb.Append(Json(Convert.ToString(pairs[i], CultureInfo.InvariantCulture))).Append(':');
            object value = pairs[i + 1];
            if (value is int || value is long) { sb.Append(Convert.ToString(value, CultureInfo.InvariantCulture)); }
            else if (value is bool) { sb.Append((bool)value ? "true" : "false"); }
            else { sb.Append(Json(Mask(Convert.ToString(value, CultureInfo.InvariantCulture)))); }
        }
        return sb.Append('}').ToString();
    }

    private static string Json(string text)
    {
        if (text == null) { return "null"; }
        var sb = new StringBuilder("\"");
        foreach (char c in text)
        {
            switch (c)
            {
                case '"': sb.Append("\\\""); break;
                case '\\': sb.Append("\\\\"); break;
                case '\n': sb.Append("\\n"); break;
                case '\r': sb.Append("\\r"); break;
                case '\t': sb.Append("\\t"); break;
                default:
                    if (c < ' ') { sb.Append("\\u").Append(((int)c).ToString("x4", CultureInfo.InvariantCulture)); }
                    else { sb.Append(c); }
                    break;
            }
        }
        return sb.Append('"').ToString();
    }

    // One event, the same shape DeathlyLauncher.ps1 writes: ts, level, source,
    // msg, and ctx / error when there are any.
    private static string EventLine(string source, string level, string message, string context, Exception error)
    {
        var line = new StringBuilder("{");
        line.Append("\"ts\":").Append(Json(DateTime.Now.ToString("yyyy-MM-dd'T'HH:mm:ss.fffzzz", CultureInfo.InvariantCulture)));
        line.Append(",\"level\":").Append(Json(level));
        line.Append(",\"source\":").Append(Json(source));
        line.Append(",\"msg\":").Append(Json(Mask(message)));
        if (context != null) { line.Append(",\"ctx\":").Append(context); }
        if (error != null)
        {
            // type/message are the innermost exception - the root cause - and chain
            // keeps every level, outermost first, since the clearest wording is not
            // always the innermost (a COMException says only its HRESULT).
            Exception root = error;
            var chain = new StringBuilder();
            for (Exception e = error; e != null; e = e.InnerException)
            {
                if (chain.Length > 0) { chain.Append(','); }
                chain.Append(Json(e.GetType().FullName + ": " + Mask(e.Message)));
                root = e;
            }
            line.Append(",\"error\":{\"type\":").Append(Json(root.GetType().FullName));
            line.Append(",\"message\":").Append(Json(Mask(root.Message)));
            if (root != error) { line.Append(",\"chain\":[").Append(chain.ToString()).Append(']'); }
            if (error.StackTrace != null) { line.Append(",\"at\":").Append(Json(Mask(error.StackTrace.Replace("\r\n", " | ").Replace("\n", " | ")))); }
            line.Append('}');
        }
        return line.Append('}').ToString();
    }

    // Appends one line. The log is the last place anything can be reported, so an
    // expected I/O failure here has nowhere further to go; anything else is a
    // real fault and is rethrown with its stack intact.
    private static void AppendLine(string path, string line)
    {
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(path));
            File.AppendAllText(path, line + "\r\n", new UTF8Encoding(false));
        }
        catch (Exception e)
        {
            if (!(e is IOException || e is UnauthorizedAccessException || e is System.Security.SecurityException)) { throw; }
        }
    }
}
