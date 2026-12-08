// DeathlyLauncher-Setup.exe - installs DeathlyLauncher for the current Windows user.
//
// It carries DeathlyLauncher.exe, DeathlyLauncher.ps1, the logo and the icon as
// embedded resources, so nothing is downloaded or compiled on the player's PC.
// Built by Build-Setup.ps1. Settings (config.json in the install folder) and
// accounts (%APPDATA%\DeathlyLauncher) are never touched, so running it again
// updates an existing install.
//
// "/update /wait:<pid>" is how DeathlyLauncher's Update button runs it: no
// questions, just a small "Updating..." window. It waits for that launcher
// (process <pid>) to close, writes the files over it, leaves the shortcuts as
// they are, and starts the launcher again.
using System;
using System.Diagnostics;
using System.Drawing;
using System.Globalization;
using System.IO;
using System.Reflection;
using System.Text;
using System.Text.RegularExpressions;
using System.Windows.Forms;

internal static class SetupProgram
{
    internal static readonly string InstallDir = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), @"Programs\DeathlyLauncher");
    internal static readonly string LogDir = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), @"DeathlyLauncher\Logs");

    // Install path -> embedded resource name.
    private static readonly string[,] Payload =
    {
        { "DeathlyLauncher.exe", "DeathlyLauncher.exe" },
        { "DeathlyLauncher.ps1", "DeathlyLauncher.ps1" },
        { @"Assets\DeathlyLogo.png", "DeathlyLogo.png" },
        { @"Assets\DeathlyLauncher.ico", "DeathlyLauncher.ico" }
    };

    // How long an update waits for the old launcher to close, and then for its
    // files to be let go of (DeathlyLauncher.exe exits just after the script).
    private const int WaitForCloseSeconds = 60;
    private const int FileBusySeconds = 30;

    [STAThread]
    private static int Main(string[] args)
    {
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        bool update = false;
        int waitFor = 0;
        foreach (string arg in args)
        {
            if (string.Equals(arg, "/update", StringComparison.OrdinalIgnoreCase)) { update = true; }
            else if (arg.StartsWith("/wait:", StringComparison.OrdinalIgnoreCase))
            {
                int.TryParse(arg.Substring(6), NumberStyles.None, CultureInfo.InvariantCulture, out waitFor);
            }
        }
        if (update) { return Update(waitFor); }
        Application.Run(new SetupForm());
        return 0;
    }

    // The Update button's path. Returns the process exit code.
    private static int Update(int waitFor)
    {
        Log("INFO", "Update started.", Ctx("installDir", InstallDir, "waitFor", waitFor), null);
        var form = new UpdateForm();
        form.Show();
        Application.DoEvents();
        try
        {
            CurrentStep = "waiting for DeathlyLauncher to close";
            WaitForProcessExit(waitFor, WaitForCloseSeconds);
            Install(false, DateTime.Now.AddSeconds(FileBusySeconds));
            Log("INFO", "Update finished.", Ctx("installDir", InstallDir), null);
        }
        catch (Exception ex)
        {
            // Any error: the player is told in a message box, with what to do
            // next, and the log keeps the full cause and the step.
            Log("ERROR", "The update failed while " + CurrentStep + ".", Ctx("installDir", InstallDir, "step", CurrentStep), ex);
            form.Close();
            MessageBox.Show("DeathlyLauncher could not update itself: " + ex.Message
                + "\r\n\r\nClose every DeathlyLauncher window and run this setup file again, or download it from the DeathlyLauncher page."
                + "\r\n\r\nA log was saved in " + Shorten(LogDir),
                "DeathlyLauncher update", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }

        form.Close();
        try
        {
            StartLauncher();
        }
        catch (Exception ex)
        {
            // Any error: the files are in place, so the update itself worked and
            // the player can start the launcher from its shortcut.
            Log("ERROR", "DeathlyLauncher could not be started after the update.", Ctx("installDir", InstallDir), ex);
            MessageBox.Show("DeathlyLauncher was updated, but could not be started: " + ex.Message
                + "\r\n\r\nStart it from its Desktop or Start menu shortcut.",
                "DeathlyLauncher update", MessageBoxButtons.OK, MessageBoxIcon.Warning);
        }
        return 0;
    }

    // Waits for the launcher that asked for the update, keeping the window drawn.
    private static void WaitForProcessExit(int processId, int timeoutSeconds)
    {
        if (processId <= 0) { return; }
        Process process;
        try { process = Process.GetProcessById(processId); }
        catch (ArgumentException) { return; } // Already closed.
        using (process)
        {
            DateTime deadline = DateTime.Now.AddSeconds(timeoutSeconds);
            while (!process.WaitForExit(200))
            {
                Application.DoEvents();
                if (DateTime.Now >= deadline)
                {
                    throw new TimeoutException("DeathlyLauncher did not close within " + timeoutSeconds + " seconds.");
                }
            }
        }
    }

    internal static Stream OpenResource(string name)
    {
        Stream stream = Assembly.GetExecutingAssembly().GetManifestResourceStream(name);
        if (stream == null)
        {
            throw new FileNotFoundException("This setup file is missing " + name + ". Download it again.");
        }
        return stream;
    }

    // What Install is doing right now, so a failure says which step it was.
    internal static string CurrentStep = "starting";

    // Environment.OSVersion reports 6.2 (Windows 8) to any program without a
    // Windows 10 manifest, which had setup.log naming the wrong Windows. The real
    // version is in the registry.
    internal static string WindowsVersion()
    {
        try
        {
            using (Microsoft.Win32.RegistryKey key = Microsoft.Win32.Registry.LocalMachine.OpenSubKey(@"SOFTWARE\Microsoft\Windows NT\CurrentVersion"))
            {
                object major = key == null ? null : key.GetValue("CurrentMajorVersionNumber");
                object build = key == null ? null : key.GetValue("CurrentBuild");
                if (major != null && build != null)
                {
                    object minor = key.GetValue("CurrentMinorVersionNumber") ?? 0;
                    object ubr = key.GetValue("UBR");
                    return major + "." + minor + "." + build + (ubr == null ? "" : "." + ubr);
                }
            }
        }
        catch (Exception e)
        {
            if (!(e is System.Security.SecurityException || e is UnauthorizedAccessException || e is IOException)) { throw; }
            Log("WARN", "The Windows version could not be read from the registry, so the one reported may be too old.", null, e);
        }
        return Environment.OSVersion.Version.ToString();
    }

    // shortcuts: also add the Desktop and Start menu shortcuts (a fresh install).
    // busyUntil: while a file is still in use, keep retrying until then; an
    // update is started just before the old launcher has fully let go.
    internal static void Install(bool shortcuts, DateTime busyUntil)
    {
        Log("INFO", "Setup started.", Ctx("installDir", InstallDir, "windows", WindowsVersion(), "shortcuts", shortcuts), null);
        CurrentStep = "creating the install folder";
        Directory.CreateDirectory(InstallDir);
        DeleteOldFiles();
        for (int i = 0; i < Payload.GetLength(0); i++)
        {
            CurrentStep = "writing " + Payload[i, 0];
            string target = Path.Combine(InstallDir, Payload[i, 0]);
            Directory.CreateDirectory(Path.GetDirectoryName(target));
            long written = WriteResource(Payload[i, 1], target, busyUntil);
            Log("DEBUG", "Wrote " + Payload[i, 0] + ".", Ctx("file", Payload[i, 0], "bytes", written), null);
        }

        if (!shortcuts)
        {
            CurrentStep = "finished";
            Log("INFO", "Setup finished: files written.", Ctx("installDir", InstallDir, "files", Payload.GetLength(0)), null);
            return;
        }
        CurrentStep = "creating the shortcuts";
        string exe = Path.Combine(InstallDir, "DeathlyLauncher.exe");
        CreateShortcut(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Desktop), "DeathlyLauncher.lnk"), exe);
        CreateShortcut(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Programs), "DeathlyLauncher.lnk"), exe);
        CurrentStep = "finished";
        Log("INFO", "Setup finished: files written, Desktop and Start menu shortcuts added.", Ctx("installDir", InstallDir, "files", Payload.GetLength(0)), null);
    }

    // Writes one embedded file. Returns its size.
    private static long WriteResource(string resource, string target, DateTime busyUntil)
    {
        bool movedAside = false;
        while (true)
        {
            try
            {
                using (Stream source = OpenResource(resource))
                using (FileStream file = File.Create(target))
                {
                    source.CopyTo(file);
                    return file.Length;
                }
            }
            catch (FileNotFoundException)
            {
                // A resource missing from this setup file: waiting will not help.
                throw;
            }
            catch (IOException)
            {
                // In use. Windows lets a running program's file be renamed, so the
                // old one is moved out of the way once: a DeathlyLauncher.exe from
                // 1.0.0 stays running for as long as a Steam game it started does.
                // It is deleted at the next install.
                if (!movedAside)
                {
                    movedAside = true;
                    if (TryMoveAside(target)) { continue; }
                }
                // Otherwise wait for a launcher that is still closing, and try again.
                if (DateTime.Now >= busyUntil) { throw; }
                Application.DoEvents();
                System.Threading.Thread.Sleep(250);
            }
        }
    }

    private const string OldFileSuffix = ".old";

    private static bool TryMoveAside(string target)
    {
        try
        {
            if (!File.Exists(target)) { return false; }
            string aside = target + "." + DateTime.Now.Ticks.ToString(CultureInfo.InvariantCulture) + OldFileSuffix;
            File.Move(target, aside);
            Log("DEBUG", "Moved a file that was in use out of the way.", Ctx("file", Path.GetFileName(target), "movedTo", Path.GetFileName(aside)), null);
            return true;
        }
        catch (Exception e)
        {
            if (!(e is IOException || e is UnauthorizedAccessException)) { throw; }
            return false;
        }
    }

    // Files moved aside by an earlier update, once nothing is using them.
    private static void DeleteOldFiles()
    {
        string[] old;
        try { old = Directory.GetFiles(InstallDir, "*" + OldFileSuffix, SearchOption.AllDirectories); }
        catch (Exception e)
        {
            if (!(e is IOException || e is UnauthorizedAccessException)) { throw; }
            return;
        }
        foreach (string file in old)
        {
            try { File.Delete(file); }
            catch (Exception e)
            {
                // Still in use: it is tried again at the next install.
                if (!(e is IOException || e is UnauthorizedAccessException)) { throw; }
            }
        }
    }

    // Windows' own shortcut maker, through COM, so setup needs no extra libraries.
    private static void CreateShortcut(string linkPath, string exe)
    {
        Type shellType = Type.GetTypeFromProgID("WScript.Shell");
        object shell = Activator.CreateInstance(shellType);
        object link = shellType.InvokeMember("CreateShortcut", BindingFlags.InvokeMethod, null, shell, new object[] { linkPath });
        Type linkType = link.GetType();
        linkType.InvokeMember("TargetPath", BindingFlags.SetProperty, null, link, new object[] { exe });
        linkType.InvokeMember("WorkingDirectory", BindingFlags.SetProperty, null, link, new object[] { InstallDir });
        linkType.InvokeMember("IconLocation", BindingFlags.SetProperty, null, link, new object[] { exe + ",0" });
        linkType.InvokeMember("Description", BindingFlags.SetProperty, null, link, new object[] { "DeathlyLauncher for Wizard101 and Pirate101" });
        linkType.InvokeMember("Save", BindingFlags.InvokeMethod, null, link, null);
    }

    internal static void StartLauncher()
    {
        var start = new ProcessStartInfo(Path.Combine(InstallDir, "DeathlyLauncher.exe"));
        start.WorkingDirectory = InstallDir;
        start.UseShellExecute = true;
        Process.Start(start);
    }

    // The Windows user folder is written as %USERPROFILE%, as the launcher does.
    internal static string Shorten(string text)
    {
        string profile = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
        if (profile.Length == 0) { return text; }
        return Regex.Replace(text, Regex.Escape(profile), "%USERPROFILE%", RegexOptions.IgnoreCase);
    }

    // setup.log, in the same folder and the same event shape as DeathlyLauncher's own logs.
    internal static void Log(string level, string message, string context, Exception error)
    {
        AppendLine(Path.Combine(LogDir, "setup.log"), EventLine("DeathlyLauncher-Setup.exe", level, message, context, error));
    }

    private static string Mask(string text)
    {
        return string.IsNullOrEmpty(text) ? text : Shorten(text);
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

internal sealed class SetupForm : Form
{
    private readonly Label status = new Label();
    private readonly Button action = new Button();
    private bool installed;

    public SetupForm()
    {
        Text = "DeathlyLauncher setup";
        ClientSize = new Size(520, 300);
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = false;
        StartPosition = FormStartPosition.CenterScreen;
        BackColor = ColorTranslator.FromHtml("#1B1D1A");
        ForeColor = ColorTranslator.FromHtml("#ECEBDF");
        Font = new Font("Segoe UI", 9.75f);
        try { Icon = new Icon(SetupProgram.OpenResource("DeathlyLauncher.ico")); }
        catch (Exception ex)
        {
            // Any error: a missing picture must never stop setup. Windows' default
            // icon is used, and the cause is kept.
            SetupProgram.Log("WARN", "The setup window's icon could not be loaded; the Windows default is used.", null, ex);
        }

        var logo = new PictureBox();
        logo.Size = new Size(72, 72);
        logo.Location = new Point(28, 28);
        logo.SizeMode = PictureBoxSizeMode.Zoom;
        try { logo.Image = Image.FromStream(SetupProgram.OpenResource("DeathlyLogo.png")); }
        catch (Exception ex)
        {
            // Any error, for the same reason: setup carries on without the picture.
            SetupProgram.Log("WARN", "The guild logo could not be shown in the setup window.", null, ex);
        }

        var title = new Label();
        title.Text = "DeathlyLauncher";
        title.Font = new Font("Segoe UI Semibold", 15f);
        title.AutoSize = true;
        title.Location = new Point(116, 32);

        var subtitle = new Label();
        subtitle.Text = "Wizard101 and Pirate101 launcher";
        subtitle.ForeColor = ColorTranslator.FromHtml("#9A9C8E");
        subtitle.AutoSize = true;
        subtitle.Location = new Point(118, 66);

        var where = new Label();
        where.Text = "Installs for your Windows account in:\r\n" + SetupProgram.Shorten(SetupProgram.InstallDir)
            + "\r\nNo administrator rights needed. Your settings and accounts are kept.";
        where.ForeColor = ColorTranslator.FromHtml("#9A9C8E");
        where.Location = new Point(28, 124);
        where.Size = new Size(464, 60);

        status.Location = new Point(28, 196);
        status.Size = new Size(464, 44);
        status.Text = string.Empty;

        action.Text = "Install";
        action.Size = new Size(140, 36);
        action.Location = new Point(352, 246);
        action.FlatStyle = FlatStyle.Flat;
        action.FlatAppearance.BorderSize = 0;
        action.BackColor = ColorTranslator.FromHtml("#C9A04F");
        action.ForeColor = ColorTranslator.FromHtml("#1B1D1A");
        action.Font = new Font("Segoe UI Semibold", 9.75f);
        action.Click += OnAction;

        Controls.Add(logo);
        Controls.Add(title);
        Controls.Add(subtitle);
        Controls.Add(where);
        Controls.Add(status);
        Controls.Add(action);
        AcceptButton = action;
    }

    private void OnAction(object sender, EventArgs e)
    {
        if (installed)
        {
            SetupProgram.StartLauncher();
            Close();
            return;
        }

        action.Enabled = false;
        status.ForeColor = ColorTranslator.FromHtml("#9A9C8E");
        status.Text = "Installing...";
        Application.DoEvents();
        try
        {
            SetupProgram.Install(true, DateTime.MinValue);
            installed = true;
            status.Text = "Installed. DeathlyLauncher is on your Desktop and in the Start menu.";
            action.Text = "Start";
        }
        catch (Exception ex)
        {
            // Any error: setup reports it in its window rather than crashing, and
            // the log gets the full cause and the step it happened in. The window
            // stays usable, so this is an ERROR, not FATAL.
            SetupProgram.Log("ERROR", "Setup failed while " + SetupProgram.CurrentStep + ".",
                SetupProgram.Ctx("installDir", SetupProgram.InstallDir, "step", SetupProgram.CurrentStep), ex);
            status.ForeColor = ColorTranslator.FromHtml("#D9665B");
            status.Text = "Setup failed: " + ex.Message + "\r\nA log was saved in " + SetupProgram.Shorten(SetupProgram.LogDir);
        }
        action.Enabled = true;
    }
}


// The only window an update shows: the logo and one line, while files are written.
internal sealed class UpdateForm : Form
{
    public UpdateForm()
    {
        Text = "DeathlyLauncher";
        ClientSize = new Size(360, 96);
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = false;
        MinimizeBox = false;
        ControlBox = false;
        StartPosition = FormStartPosition.CenterScreen;
        BackColor = ColorTranslator.FromHtml("#1B1D1A");
        ForeColor = ColorTranslator.FromHtml("#ECEBDF");
        Font = new Font("Segoe UI", 9.75f);
        try { Icon = new Icon(SetupProgram.OpenResource("DeathlyLauncher.ico")); }
        catch (Exception ex)
        {
            // Any error: a missing picture must never stop the update.
            SetupProgram.Log("WARN", "The setup window's icon could not be loaded; the Windows default is used.", null, ex);
        }

        var logo = new PictureBox();
        logo.Size = new Size(56, 56);
        logo.Location = new Point(20, 20);
        logo.SizeMode = PictureBoxSizeMode.Zoom;
        try { logo.Image = Image.FromStream(SetupProgram.OpenResource("DeathlyLogo.png")); }
        catch (Exception ex)
        {
            SetupProgram.Log("WARN", "The guild logo could not be shown in the setup window.", null, ex);
        }

        var text = new Label();
        text.Text = "Updating DeathlyLauncher...";
        text.Font = new Font("Segoe UI Semibold", 11f);
        text.AutoSize = true;
        text.Location = new Point(92, 37);

        Controls.Add(logo);
        Controls.Add(text);
    }
}
