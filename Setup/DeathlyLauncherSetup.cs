// DeathlyLauncher-Setup.exe - installs DeathlyLauncher for the current Windows user.
//
// It carries DeathlyLauncher.exe, DeathlyLauncher.ps1, the logo and the icon as
// embedded resources, so nothing is downloaded or compiled on the player's PC.
// Built by Build-Setup.ps1. Settings (config.json in the install folder) and
// accounts (%APPDATA%\DeathlyLauncher) are never touched, so running it again
// updates an existing install.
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

    [STAThread]
    private static void Main()
    {
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        Application.Run(new SetupForm());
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

    internal static void Install()
    {
        Log("INFO", "Setup started.", Ctx("installDir", InstallDir, "windows", WindowsVersion()), null);
        CurrentStep = "creating the install folder";
        Directory.CreateDirectory(InstallDir);
        for (int i = 0; i < Payload.GetLength(0); i++)
        {
            CurrentStep = "writing " + Payload[i, 0];
            string target = Path.Combine(InstallDir, Payload[i, 0]);
            Directory.CreateDirectory(Path.GetDirectoryName(target));
            long written;
            using (Stream source = OpenResource(Payload[i, 1]))
            using (FileStream file = File.Create(target))
            {
                source.CopyTo(file);
                written = file.Length;
            }
            Log("DEBUG", "Wrote " + Payload[i, 0] + ".", Ctx("file", Payload[i, 0], "bytes", written), null);
        }

        CurrentStep = "creating the shortcuts";
        string exe = Path.Combine(InstallDir, "DeathlyLauncher.exe");
        CreateShortcut(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Desktop), "DeathlyLauncher.lnk"), exe);
        CreateShortcut(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Programs), "DeathlyLauncher.lnk"), exe);
        CurrentStep = "finished";
        Log("INFO", "Setup finished: files written, Desktop and Start menu shortcuts added.", Ctx("installDir", InstallDir, "files", Payload.GetLength(0)), null);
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
            SetupProgram.Install();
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
