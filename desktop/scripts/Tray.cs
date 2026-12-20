using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Threading;
using System.Windows.Forms;
using Microsoft.Win32;

internal static class Tray
{
    const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";
    const string Entry = "CouchPadTray";
    static readonly string Folder = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "CouchPad");
    static readonly string Command = "\"" + Application.ExecutablePath + "\"";
    static readonly string Marker = Path.Combine(Folder, "ble.enabled");
    static Process child;

    static bool Running { get { return child != null && !child.HasExited; } }

    static void Start()
    {
        if (Running) return;
        Stop();
        Directory.CreateDirectory(Folder);
        var info = new ProcessStartInfo(Path.Combine(Application.StartupPath, "couchpad-daemon.exe"));
        info.UseShellExecute = false;
        info.CreateNoWindow = true;
        info.WorkingDirectory = Folder;
        info.Arguments = "--no-qr --config \"" + Path.Combine(Folder, "config.yaml") + "\"";
        if (File.Exists(Marker)) info.Arguments += " --ble";
        child = Process.Start(info);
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

    static void ToggleBluetooth()
    {
        if (File.Exists(Marker)) File.Delete(Marker);
        else using (File.Open(Marker, FileMode.CreateNew)) { }
        if (Running) { Stop(); Start(); }
    }

    static void ShowPairing()
    {
        var info = new ProcessStartInfo(Path.Combine(Application.StartupPath, "couchpad-daemon.exe"));
        info.UseShellExecute = false;
        info.CreateNoWindow = true;
        info.RedirectStandardOutput = true;
        info.RedirectStandardError = true;
        info.Arguments = "--pairing-qr-only --config \"" + Path.Combine(Folder, "config.yaml") + "\"";
        string[] rows;
        using (var qr = Process.Start(info))
        {
            qr.BeginErrorReadLine();
            rows = qr.StandardOutput.ReadToEnd().Split(new char[] { '\r', '\n' }, StringSplitOptions.RemoveEmptyEntries);
            qr.WaitForExit();
            if (qr.ExitCode != 0 || rows.Length < 21 || rows.Length > 177)
                throw new InvalidDataException("无法生成配对二维码，请检查配置并重新启动服务。");
        }
        int n = rows.Length;
        int scale = 360 / (n + 8);
        int side = (n + 8) * scale;
        using (var image = new Bitmap(side, side))
        using (var window = new Form())
        {
            using (var g = Graphics.FromImage(image))
            {
                g.Clear(Color.White);
                for (int y = 0; y < n; ++y)
                {
                    if (rows[y].Length != n) throw new InvalidDataException();
                    for (int x = 0; x < n; ++x)
                    {
                        if (rows[y][x] == '1')
                            g.FillRectangle(Brushes.Black, (x + 4) * scale, (y + 4) * scale, scale, scale);
                        else if (rows[y][x] != '0') throw new InvalidDataException();
                    }
                }
            }
            window.Text = "使用 CouchPad 扫码配对";
            window.FormBorderStyle = FormBorderStyle.FixedDialog;
            window.MaximizeBox = window.MinimizeBox = false;
            window.StartPosition = FormStartPosition.CenterScreen;
            window.ClientSize = new Size(side, side + 36);
            window.Controls.Add(new PictureBox { Image = image, Size = image.Size });
            window.Controls.Add(new Label { Text = "二维码包含配对密钥，请勿分享。", Dock = DockStyle.Bottom,
                Height = 36, TextAlign = ContentAlignment.MiddleCenter });
            window.ShowDialog();
        }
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
        catch (Exception e) { MessageBox.Show(e.Message, "CouchPad", MessageBoxButtons.OK, MessageBoxIcon.Error); }
    }

    [STAThread]
    static void Main()
    {
        bool first;
        using (var instance = new Mutex(true, @"Local\CouchPadTray", out first))
        {
            if (!first) return;
            Application.EnableVisualStyles();
            using (var menu = new ContextMenuStrip())
            using (var icon = new NotifyIcon())
            {
                var status = menu.Items.Add("CouchPad");
                status.Enabled = false;
                var pairing = menu.Items.Add("显示配对二维码…", null, delegate { Attempt(ShowPairing); });
                var bluetooth = new ToolStripMenuItem("启用蓝牙 (BLE)");
                bluetooth.Click += delegate { Attempt(ToggleBluetooth); };
                menu.Items.Add(bluetooth);
                menu.Items.Add(new ToolStripSeparator());
                var toggle = menu.Items.Add("启动服务");
                toggle.Click += delegate { if (Running) Attempt(Stop); else Attempt(Start); };
                menu.Items.Add("打开配置目录…", null, delegate {
                    Attempt(delegate { Process.Start("explorer.exe", "\"" + Folder + "\""); });
                });
                menu.Items.Add(new ToolStripSeparator());
                var login = new ToolStripMenuItem("登录时启动");
                login.Click += delegate { Attempt(ToggleLogin); };
                menu.Items.Add(login);
                menu.Items.Add(new ToolStripSeparator());
                menu.Items.Add("退出 CouchPad", null, delegate { Application.ExitThread(); });
                menu.Opening += delegate {
                    bool running = Running;
                    status.Text = running ? "CouchPad · 运行中" : "CouchPad · 已停止" +
                        (child == null ? "" : " (" + child.ExitCode + ")");
                    pairing.Enabled = running;
                    bluetooth.Checked = File.Exists(Marker);
                    toggle.Text = running ? "停止服务" : "启动服务";
                    login.Enabled = false;
                    Attempt(delegate { login.Checked = Enabled(); login.Enabled = true; });
                };
                icon.Text = "CouchPad";
                icon.Icon = SystemIcons.Application;
                icon.ContextMenuStrip = menu;
                icon.Visible = true;
                try { Attempt(Start); Application.Run(); }
                finally { icon.Visible = false; Attempt(Stop); }
            }
        }
    }
}
