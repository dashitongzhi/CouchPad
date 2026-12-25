using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Windows.Forms;
using Microsoft.Win32;

internal static partial class Tray
{
    const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";
    const string Entry = "LazyDeckTray";
    static readonly string Folder = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "LazyDeck");
    static readonly string ConfigFile = Path.Combine(Folder, "config.yaml");
    static readonly string LogFile = Path.Combine(Folder, "daemon.log");
    static readonly string Command = "\"" + Application.ExecutablePath + "\"";
    static readonly string Marker = Path.Combine(Folder, "ble.enabled");
    static readonly object LogLock = new object();
    static Process child;
    static Icon appIcon;
    static bool pairingOpen;

    [DllImport("user32.dll")]
    static extern bool SetProcessDPIAware();

    static bool Running { get { return child != null && !child.HasExited; } }

    static string DaemonPath
    {
        get { return Path.Combine(Application.StartupPath, "lazydeck-daemon.exe"); }
    }

    static Icon LoadAppIcon()
    {
        try
        {
            Icon extracted = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
            if (extracted != null) return extracted;
        }
        catch { }
        return SystemIcons.Application;
    }

    static void AppendLog(string line)
    {
        if (line == null) return;
        lock (LogLock)
        {
            try
            {
                line = Regex.Replace(line, @"\x1B\[[0-9;]*m", "");
                UpdateSessions(line);
                File.AppendAllText(
                    LogFile,
                    DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss ") + line + Environment.NewLine,
                    Encoding.UTF8);
            }
            catch { }
        }
    }

    static void Start()
    {
        if (Running) return;
        Stop();
        sessionCount = 0;
        Directory.CreateDirectory(Folder);
        if (!File.Exists(DaemonPath))
            throw new FileNotFoundException("未找到 lazydeck-daemon.exe，请确保与 LazyDeck.exe 在同一目录。", DaemonPath);

        lock (LogLock)
        {
            try
            {
                File.WriteAllText(
                    LogFile,
                    "=== LazyDeck daemon started at " + DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + " ===" + Environment.NewLine,
                    Encoding.UTF8);
            }
            catch { }
        }

        var info = new ProcessStartInfo(DaemonPath);
        ApplyAddress(info);
        info.UseShellExecute = false;
        info.CreateNoWindow = true;
        info.WorkingDirectory = Folder;
        info.RedirectStandardOutput = true;
        info.RedirectStandardError = true;
        info.StandardOutputEncoding = Encoding.UTF8;
        info.StandardErrorEncoding = Encoding.UTF8;
        info.EnvironmentVariables["RUST_LOG"] = "info";
        info.Arguments = "--no-qr --config \"" + ConfigFile + "\"";
        if (File.Exists(AndroidMarker)) info.Arguments += " --android-usb";
        if (File.Exists(Marker)) info.Arguments += " --ble";

        var proc = new Process();
        proc.StartInfo = info;
        proc.OutputDataReceived += delegate(object sender, DataReceivedEventArgs e)
        {
            if (!String.IsNullOrEmpty(e.Data)) AppendLog(e.Data);
        };
        proc.ErrorDataReceived += delegate(object sender, DataReceivedEventArgs e)
        {
            if (!String.IsNullOrEmpty(e.Data)) AppendLog("[stderr] " + e.Data);
        };
        proc.Start();
        proc.BeginOutputReadLine();
        proc.BeginErrorReadLine();
        child = proc;
    }

    static void Stop()
    {
        if (child == null) return;
        if (Running)
        {
            try { child.Kill(); }
            catch (InvalidOperationException) { if (Running) throw; }
            if (!child.WaitForExit(2000)) throw new TimeoutException("服务未能及时停止");
        }
        child.Dispose();
        child = null;
    }

    static void Restart()
    {
        Stop();
        Start();
    }

    static void ToggleBluetooth()
    {
        Directory.CreateDirectory(Folder);
        if (File.Exists(Marker)) File.Delete(Marker);
        else using (File.Open(Marker, FileMode.CreateNew)) { }
        if (Running) { Stop(); Start(); }
    }

    static string RunDaemonHelper(string flag, out int exitCode)
    {
        var info = new ProcessStartInfo(DaemonPath);
        ApplyAddress(info);
        info.UseShellExecute = false;
        info.CreateNoWindow = true;
        info.RedirectStandardOutput = true;
        info.RedirectStandardError = true;
        info.StandardOutputEncoding = Encoding.UTF8;
        info.StandardErrorEncoding = Encoding.UTF8;
        info.Arguments = flag + " --config \"" + ConfigFile + "\"";
        using (var proc = Process.Start(info))
        {
            proc.BeginErrorReadLine();
            string stdout = proc.StandardOutput.ReadToEnd();
            proc.WaitForExit();
            exitCode = proc.ExitCode;
            return stdout;
        }
    }

    static string ExtractJsonString(string json, string key)
    {
        Match m = Regex.Match(json ?? "", "\"" + Regex.Escape(key) + "\"\\s*:\\s*\"([^\"]*)\"");
        return m.Success ? m.Groups[1].Value : "";
    }

    static string ExtractJsonNumber(string json, string key)
    {
        Match m = Regex.Match(json ?? "", "\"" + Regex.Escape(key) + "\"\\s*:\\s*([0-9]+)");
        return m.Success ? m.Groups[1].Value : "";
    }

    static Bitmap BuildPairingBitmap(out string hostName, out string lanAddress)
    {
        hostName = Environment.MachineName;
        lanAddress = "";
        string[] rows = null;
        for (int attempt = 0; attempt < 15; attempt++)
        {
            int qrCode;
            string output = RunDaemonHelper("--pairing-qr-only", out qrCode);
            if (qrCode == 0)
            {
                string[] candidate = output.Split(new char[] { '\r', '\n' }, StringSplitOptions.RemoveEmptyEntries);
                if (candidate.Length >= 21 && candidate.Length <= 177)
                {
                    rows = candidate;
                    break;
                }
            }
            if (!Running) break;
            Thread.Sleep(150);
        }

        if (rows == null)
            throw new InvalidDataException("无法生成配对二维码，请确认服务正在运行并检查配置日志。");

        int netCode;
        string netJson = RunDaemonHelper("--network-info", out netCode);
        if (netCode == 0)
        {
            string h = ExtractJsonString(netJson, "host");
            string p = ExtractJsonNumber(netJson, "port");
            string n = ExtractJsonString(netJson, "name");
            if (!String.IsNullOrEmpty(n)) hostName = n;
            if (!String.IsNullOrEmpty(h) && !String.IsNullOrEmpty(p))
                lanAddress = h + ":" + p;
        }

        int size = rows.Length;
        int scale = Math.Max(4, 340 / (size + 8));
        int side = (size + 8) * scale;
        var image = new Bitmap(side, side);
        using (var g = Graphics.FromImage(image))
        {
            g.Clear(Color.White);
            for (int y = 0; y < size; ++y)
            {
                if (rows[y].Length != size)
                {
                    image.Dispose();
                    throw new InvalidDataException("配对二维码数据格式异常。");
                }
                for (int x = 0; x < size; ++x)
                {
                    if (rows[y][x] == '1')
                        g.FillRectangle(Brushes.Black, (x + 4) * scale, (y + 4) * scale, scale, scale);
                    else if (rows[y][x] != '0')
                    {
                        image.Dispose();
                        throw new InvalidDataException("配对二维码包含无效字符。");
                    }
                }
            }
        }
        return image;
    }

    static void ShowPairing()
    {
        if (pairingOpen) return;
        if (!Running)
        {
            MessageBox.Show("请先启动 LazyDeck 服务后再查看配对二维码。", "LazyDeck", MessageBoxButtons.OK, MessageBoxIcon.Information);
            return;
        }

        pairingOpen = true;
        try
        {
            string hostName;
            string lanAddress;
            Bitmap initialImage = BuildPairingBitmap(out hostName, out lanAddress);

            using (var window = new Form())
            using (var titleFont = new Font("Microsoft YaHei UI", 11F, FontStyle.Bold))
            using (var addrFont = new Font("Consolas", 9.5F, FontStyle.Regular))
            using (var hintFont = new Font("Microsoft YaHei UI", 8.5F, FontStyle.Regular))
            {
                window.Text = "LazyDeck 配对二维码";
                window.Icon = appIcon;
                window.FormBorderStyle = FormBorderStyle.FixedDialog;
                window.MaximizeBox = false;
                window.MinimizeBox = false;
                window.StartPosition = FormStartPosition.CenterScreen;
                window.BackColor = Color.White;

                float dpiScale = 1.0f;
                using (var g = window.CreateGraphics())
                {
                    dpiScale = Math.Max(1.0f, g.DpiX / 96.0f);
                }
                Func<int, int> S = delegate(int px) { return (int)Math.Ceiling(px * dpiScale); };

                int qrBoxSize = Math.Max(initialImage.Width, S(240));
                int pad = S(20);
                int clientW = Math.Max(S(380), qrBoxSize + pad * 2);

                int titleH = S(28);
                int addrH = S(24);
                int btnH = S(34);
                int hintH = S(28);

                var titleLabel = new Label();
                titleLabel.Text = hostName;
                titleLabel.Font = titleFont;
                titleLabel.ForeColor = Color.FromArgb(24, 24, 27);
                titleLabel.TextAlign = ContentAlignment.MiddleCenter;
                titleLabel.SetBounds(pad, S(14), clientW - pad * 2, titleH);

                var addrLabel = new Label();
                addrLabel.Text = String.IsNullOrEmpty(lanAddress) ? "LAN: 自动发现" : "LAN: " + lanAddress;
                addrLabel.Font = addrFont;
                addrLabel.ForeColor = Color.FromArgb(82, 82, 91);
                addrLabel.TextAlign = ContentAlignment.MiddleCenter;
                addrLabel.SetBounds(pad, titleLabel.Bottom + S(2), clientW - pad * 2, addrH);

                var picture = new PictureBox();
                picture.Image = initialImage;
                picture.SizeMode = PictureBoxSizeMode.Zoom;
                picture.SetBounds((clientW - qrBoxSize) / 2, addrLabel.Bottom + S(8), qrBoxSize, qrBoxSize);

                int btnY = picture.Bottom + S(12);
                int btnW = S(116);
                int gap = S(12);
                int startX = (clientW - (btnW * 2 + gap)) / 2;

                var copyBtn = new Button();
                copyBtn.Text = "复制地址";
                copyBtn.Enabled = !String.IsNullOrEmpty(lanAddress);
                copyBtn.SetBounds(startX, btnY, btnW, btnH);
                copyBtn.Click += delegate
                {
                    if (!String.IsNullOrEmpty(lanAddress))
                    {
                        Clipboard.SetText(lanAddress);
                        copyBtn.Text = "已复制";
                    }
                };

                var refreshBtn = new Button();
                refreshBtn.Text = "刷新二维码";
                refreshBtn.SetBounds(startX + btnW + gap, btnY, btnW, btnH);
                refreshBtn.Click += delegate
                {
                    Attempt(delegate
                    {
                        string nextHost;
                        string nextAddr;
                        Bitmap nextBmp = BuildPairingBitmap(out nextHost, out nextAddr);
                        Image old = picture.Image;
                        picture.Image = nextBmp;
                        if (old != null) old.Dispose();
                        hostName = nextHost;
                        lanAddress = nextAddr;
                        titleLabel.Text = hostName;
                        addrLabel.Text = String.IsNullOrEmpty(lanAddress) ? "LAN: 自动发现" : "LAN: " + lanAddress;
                        copyBtn.Text = "复制地址";
                        copyBtn.Enabled = !String.IsNullOrEmpty(lanAddress);
                    });
                };

                var hintLabel = new Label();
                hintLabel.Text = "二维码包含配对密钥，请勿分享 · 首次连接请允许防火墙放行";
                hintLabel.Font = hintFont;
                hintLabel.ForeColor = Color.FromArgb(113, 113, 122);
                hintLabel.TextAlign = ContentAlignment.MiddleCenter;
                hintLabel.SetBounds(S(12), copyBtn.Bottom + S(8), clientW - S(24), hintH);

                window.ClientSize = new Size(clientW, hintLabel.Bottom + S(10));
                window.Controls.Add(titleLabel);
                window.Controls.Add(addrLabel);
                window.Controls.Add(picture);
                window.Controls.Add(copyBtn);
                window.Controls.Add(refreshBtn);
                window.Controls.Add(hintLabel);

                try
                {
                    window.ShowDialog();
                }
                finally
                {
                    if (picture.Image != null)
                    {
                        picture.Image.Dispose();
                        picture.Image = null;
                    }
                }
            }
        }
        finally
        {
            pairingOpen = false;
        }
    }

    static void OpenConfigFile()
    {
        if (!File.Exists(ConfigFile))
        {
            MessageBox.Show("尚未生成配置文件，请先启动服务。", "LazyDeck", MessageBoxButtons.OK, MessageBoxIcon.Information);
            return;
        }
        try
        {
            var psi = new ProcessStartInfo(ConfigFile);
            psi.UseShellExecute = true;
            Process.Start(psi);
        }
        catch
        {
            Process.Start("notepad.exe", "\"" + ConfigFile + "\"");
        }
    }

    static void OpenLogFile()
    {
        if (!File.Exists(LogFile))
        {
            MessageBox.Show("暂无运行日志。", "LazyDeck", MessageBoxButtons.OK, MessageBoxIcon.Information);
            return;
        }
        Process.Start("notepad.exe", "\"" + LogFile + "\"");
    }

    static bool Enabled()
    {
        using (var key = Registry.CurrentUser.OpenSubKey(RunKey))
            return key != null && String.Equals(key.GetValue(Entry) as string, Command,
                                                StringComparison.OrdinalIgnoreCase);
    }

    static void ToggleLogin()
    {
        using (var key = Registry.CurrentUser.CreateSubKey(RunKey))
        {
            if (Enabled()) key.DeleteValue(Entry, false);
            else key.SetValue(Entry, Command);
        }
    }

    static void Attempt(Action action)
    {
        try { action(); }
        catch (Exception e) { MessageBox.Show(e.Message, "LazyDeck", MessageBoxButtons.OK, MessageBoxIcon.Error); }
    }

    [STAThread]
    static void Main()
    {
        try { SetProcessDPIAware(); } catch { }

        bool first;
        using (var instance = new Mutex(true, @"Local\LazyDeckTray", out first))
        {
            if (!first) return;
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            appIcon = LoadAppIcon();

            SessionEndingEventHandler onSessionEnding = delegate { Attempt(Stop); };
            SystemEvents.SessionEnding += onSessionEnding;

            using (var menu = new ContextMenuStrip())
            using (var icon = new NotifyIcon())
            {
                var status = menu.Items.Add("LazyDeck");
                status.Enabled = false;
                var center = menu.Items.Add("打开控制中心…", null, delegate { Attempt(ShowCenter); });
                center.Font = new Font(center.Font, FontStyle.Bold);
                var pairing = menu.Items.Add("显示配对二维码…", null, delegate { Attempt(ShowPairing); });

                var bluetooth = new ToolStripMenuItem("启用蓝牙 (BLE)");
                bluetooth.Click += delegate { Attempt(ToggleBluetooth); };
                menu.Items.Add(bluetooth);
                menu.Items.Add(new ToolStripSeparator());
                var toggle = menu.Items.Add("启动服务");
                toggle.Click += delegate { if (Running) Attempt(Stop); else Attempt(Start); };
                var restart = menu.Items.Add("重启服务", null, delegate { Attempt(Restart); });
                menu.Items.Add(new ToolStripSeparator());
                menu.Items.Add("编辑配置 (config.yaml)…", null, delegate { Attempt(OpenConfigFile); });
                menu.Items.Add("打开配置目录…", null, delegate
                {
                    Attempt(delegate
                    {
                        Directory.CreateDirectory(Folder);
                        Process.Start("explorer.exe", "\"" + Folder + "\"");
                    });
                });
                menu.Items.Add("查看运行日志…", null, delegate { Attempt(OpenLogFile); });
                menu.Items.Add(new ToolStripSeparator());
                var login = new ToolStripMenuItem("登录时启动");
                login.Click += delegate { Attempt(ToggleLogin); };
                menu.Items.Add(login);
                menu.Items.Add(new ToolStripSeparator());
                menu.Items.Add("退出 LazyDeck", null, delegate { Application.ExitThread(); });

                menu.Opening += delegate
                {
                    bool running = Running;
                    status.Text = running ? "LazyDeck · 运行中" : "LazyDeck · 已停止" +
                        (child == null ? "" : " (" + child.ExitCode + ")");
                    pairing.Enabled = running;
                    restart.Enabled = running;
                    bluetooth.Checked = File.Exists(Marker);
                    toggle.Text = running ? "停止服务" : "启动服务";
                    login.Enabled = false;
                    Attempt(delegate { login.Checked = Enabled(); login.Enabled = true; });
                };

                icon.Text = "LazyDeck（双击打开控制中心）";
                icon.Icon = appIcon;
                icon.ContextMenuStrip = menu;
                icon.DoubleClick += delegate { Attempt(ShowCenter); };
                icon.Visible = true;

                try
                {
                    Attempt(Start);
                    if (Array.IndexOf(Environment.GetCommandLineArgs(), "--control-center") >= 0)
                        Attempt(ShowCenter);
                    Application.Run();
                }
                finally
                {
                    SystemEvents.SessionEnding -= onSessionEnding;
                    icon.Visible = false;
                    Attempt(Stop);
                }
            }
        }
    }
}
