using System;
using System.Linq;
using System.IO;
using System.Drawing;
using System.Windows.Forms;
using System.Threading.Tasks;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using Microsoft.Web.WebView2.WinForms;
using Microsoft.Web.WebView2.Core;

partial class Program : Form
{
    [DllImport("user32")]
    static extern bool SetProcessDPIAware();
    [STAThread]
    static void Main()
    {
        SetProcessDPIAware();
        Application.EnableVisualStyles();
        using (var mutex = new System.Threading.Mutex(true, "Local\\WeChatRemoteDesktop", out bool first))
        {
            if (!first)
            {
                MessageBox.Show("微信远程已运行，请从系统托盘打开。");
                return;
            }
            Application.Run(new Program());
        }
    }
    readonly Label message = new Label { Dock = DockStyle.Fill, TextAlign = ContentAlignment.MiddleCenter,
                                         Text = "请打开「连接」设置远程微信", ForeColor = Color.DimGray };
    readonly Panel viewport = new Panel { Dock = DockStyle.Fill };
    readonly NotifyIcon tray = new NotifyIcon();
    readonly Timer sizing = new Timer { Interval = 260 };
    WebView2 web;
    Profile profile = Profile.Load();
    Tunnel proxy;
    Stream control;
    int epoch, extra, tall, top;
    bool configuring, quitting, waiting;
    readonly Dictionary<string, Card> cards = new Dictionary<string, Card>();
    void Restore()
    {
        Show();
        WindowState = FormWindowState.Normal;
        Activate();
    }
    public Program()
    {
        Text = "微信远程";
        Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
        BackColor = Color.White;
        Font = new Font("Microsoft YaHei UI", 10);
        MinimumSize = new Size(740, 520);
        ClientSize = new Size(Math.Min(1120, Screen.PrimaryScreen.WorkingArea.Width - 70),
                              Math.Min(790, Screen.PrimaryScreen.WorkingArea.Height - 100));
        StartPosition = FormStartPosition.CenterScreen;
        var bar = new MenuStrip();
        var conn = new ToolStripMenuItem("连接");
        conn.DropDownItems.Add(
            new ToolStripMenuItem("远程连接设置…", null, (s, e) => Configure(), Keys.Control | Keys.Oemcomma));
        conn.DropDownItems.Add(new ToolStripMenuItem("重新连接", null, (s, e) => Connect(), Keys.Control | Keys.R));
        conn.DropDownItems.Add("退出", null, (s, e) => Quit());
        bar.Items.Add(conn);
        bar.Items.Add("收至托盘", null, (s, e) => Hide());
        MainMenuStrip = bar;
        Controls.Add(viewport);
        viewport.Controls.Add(message);
        Controls.Add(bar);
        tray.Text = Text;
        tray.Icon = Icon;
        tray.ContextMenuStrip = new ContextMenuStrip();
        tray.ContextMenuStrip.Items.Add("打开微信远程", null, (s, e) => Restore());
        tray.ContextMenuStrip.Items.Add("连接设置", null,
                                        (s, e) =>
                                        {
                                            Restore();
                                            Configure();
                                        });
        tray.ContextMenuStrip.Items.Add("退出", null, (s, e) => Quit());
        tray.DoubleClick += (s, e) => Restore();
        tray.Visible = true;
        FormClosing += (s, e) =>
        {
            if (!quitting && e.CloseReason == CloseReason.UserClosing)
            {
                e.Cancel = true;
                Hide();
            }
            else
            {
                Reset();
                tray.Dispose();
            }
        };
        viewport.Resize += (s, e) =>
        {
            if (WindowState != FormWindowState.Minimized)
            {
                sizing.Stop();
                sizing.Start();
            }
        };
        sizing.Tick += (s, e) =>
        {
            sizing.Stop();
            if (WindowState != FormWindowState.Minimized)
            {
                Fit();
                Send("size " + RemoteWidth + " " + RemoteHeight);
            }
        };
        Shown += (s, e) =>
        {
            if (profile == null)
                Configure();
            else
                Connect();
        };
    }
    void Quit()
    {
        quitting = true;
        Close();
    }
    void Configure()
    {
        if (configuring)
            return;
        configuring = true;
        using (var dialog = new Setup(profile))
        {
            if (dialog.ShowDialog(this) == DialogResult.OK)
            {
                profile = dialog.Result;
                Connect();
            }
        }
        configuring = false;
    }
    void Reset()
    {
        epoch++;
        control?.Dispose();
        control = null;
        foreach (var c in cards.Values)
            c.Dispose();
        cards.Clear();
        web?.Dispose();
        web = null;
        proxy?.Dispose();
        proxy = null;
        waiting = false;
        top = extra = tall = 0;
        message.Show();
    }
    // The bridge consumes pixel coordinates. Keep the video dimensions even.
    int RemoteWidth => (viewport.Width + 1) & ~1;
    int RemoteHeight => (viewport.Height + top + 1) & ~1;
    void Fit()
    {
        web?.SetBounds(0, -top, RemoteWidth + extra, Math.Max(RemoteHeight, tall));
    }
    public void Send(string command)
    {
        try
        {
            var bytes = System.Text.Encoding.ASCII.GetBytes(command + "\n");
            control?.Write(bytes, 0, bytes.Length);
        }
        catch
        {
        }
    }
    async void Connect()
    {
        if (profile == null)
        {
            Configure();
            return;
        }
        Reset();
        int id = epoch;
        try
        {
            message.Text = "正在连接远程微信…";
            var stream = await profile.Open("windows", RemoteWidth, RemoteHeight);
            if (epoch != id)
            {
                stream.Dispose();
                return;
            }
            control = stream;
            proxy = new Tunnel(profile);
            string origin = proxy.Url;
            var view = web = new WebView2 { Visible = false, AllowExternalDrop = true };
            viewport.Controls.Add(view);
            Fit();
            var env = await CoreWebView2Environment.CreateAsync(null, Path.Combine(Profile.Home, "Browser"));
            if (id != epoch)
                return;
            await view.EnsureCoreWebView2Async(env);
            if (id != epoch)
                return;
            var core = view.CoreWebView2;
            using (var g = view.CreateGraphics()) view.ZoomFactor = 96.0 / g.DpiX;
            core.PermissionRequested += (s, e) =>
            {
                if (e.PermissionKind == CoreWebView2PermissionKind.ClipboardRead && !e.IsUserInitiated)
                {
                    e.SavesInProfile = false;
                    e.State = CoreWebView2PermissionState.Deny;
                }
            };
            core.Settings.AreDefaultContextMenusEnabled = false;
            core.Settings.IsZoomControlEnabled = false;
            core.Settings.IsStatusBarEnabled = false;
            core.Settings.AreDevToolsEnabled = false;
            core.BasicAuthenticationRequested += (s, e) =>
            {
                if (id == epoch && e.Uri.StartsWith(origin, StringComparison.Ordinal))
                {
                    e.Response.UserName = profile.User;
                    e.Response.Password = profile.Password();
                }
                else
                    e.Cancel = true;
            };
            core.NavigationStarting += (s, e) =>
            {
                if (!e.Uri.StartsWith(origin, StringComparison.Ordinal))
                    e.Cancel = true;
            };
            core.NewWindowRequested += (s, e) => e.Handled = true;
            core.DocumentTitleChanged += (s, e) =>
            {
                if (!ContainsFocus && core.DocumentTitle.StartsWith("("))
                    tray.ShowBalloonTip(2500, Text, "微信有新提醒", ToolTipIcon.Info);
            };
            core.NavigationCompleted += (s, e) =>
            {
                if (epoch == id && waiting)
                    Wake(id);
            };
            core.WebMessageReceived += (s, e) =>
            {
                if (id != epoch || !e.Source.StartsWith(origin, StringComparison.Ordinal))
                    return;
                if (e.Source != origin)
                    return;
                string raw;
                try
                {
                    raw = e.TryGetWebMessageAsString();
                }
                catch
                {
                    return;
                }
                if (raw == "caret")
                {
                    Locate(id);
                    return;
                }
                if (raw == "reconnect" || raw == "settings")
                {
                    BeginInvoke(new Action(() =>
                                           {
                                               if (raw == "settings")
                                                   Configure();
                                               else
                                                   Connect();
                                           }));
                    return;
                }
                var data = raw.Split(',');
                if (data.Length == 3 && data[0] == "drop" && int.TryParse(data[1], out int x) &&
                    int.TryParse(data[2], out int y) && e.AdditionalObjects != null)
                    Transfer.Drop(this, profile,
                                  e.AdditionalObjects.OfType<CoreWebView2File>().Select(f => f.Path).ToArray(), x, y);
                if (data[0] == "drag")
                    Transfer.Export(this, profile);
            };
            await core.AddScriptToExecuteOnDocumentCreatedAsync(
                File.ReadAllText(Path.Combine(Application.StartupPath, "client.js")));
            if (epoch != id)
                return;
            core.Navigate(origin);
            var reader = new StreamReader(stream);
            while (epoch == id)
            {
                string line = await reader.ReadLineAsync();
                if (epoch != id)
                    return;
                if (line == null)
                    throw new IOException("远端已断开");
                UpdateWindows(line);
            }
        }
        catch (Exception e)
        {
            if (epoch != id)
                return;
            Reset();
            int retry = epoch;
            if (e is WebView2RuntimeNotFoundException)
            {
                message.Text = "请安装 Microsoft Edge WebView2 运行时后重新连接";
                return;
            }
            message.Text = "连接失败 · " + e.Message + "\n请检查连接设置，10 秒后重试";
            await Task.Delay(10000);
            if (epoch == retry && !configuring && !IsDisposed && Visible)
                Connect();
        }
    }
    int wakeSerial;
    async void Wake(int id)
    {
        int ticket = ++wakeSerial;
        await Task.Delay(1200);
        if (id != epoch || ticket != wakeSerial || !waiting)
            return;
        try
        {
            await web.ExecuteScriptAsync("window.wakeRemote?.().catch(()=>{})");
        }
        catch
        {
        }
    }
    void UpdateWindows(string line)
    {
        var parts = line.Split(' ');
        var ids = new HashSet<string>();
        extra = tall = 0;
        top = parts[0] == "main" ? 32 : 0;
        foreach (string item in parts.Skip(1))
        {
            var f = item.Split(',');
            if (f.Length != 5)
                continue;
            string key = f[0];
            int w = int.Parse(f[2]), h = int.Parse(f[3]);
            ids.Add(key);
            extra += w;
            tall = Math.Max(tall, h);
            if (cards.TryGetValue(key, out var c) && !c.IsDisposed && c.W == w && c.H == h)
                continue;
            c?.Dispose();
            c = cards[key] = new Card(this, profile, key, w, h, f[4]);
            c.Show(this);
        }
        foreach (var k in cards.Keys.Except(ids).ToArray())
        {
            cards[k].Dispose();
            cards.Remove(k);
        }
        Fit();
        Send("size " + RemoteWidth + " " + RemoteHeight);
        waiting = parts[0] == "waiting";
        if (waiting)
            Wake(epoch);
        message.Text = "等待微信窗口 · Ctrl+R 重新连接";
        message.Visible = waiting;
        web.Visible = !waiting;
        if (!waiting && cards.Count == 0)
            web.Focus();
    }
}
