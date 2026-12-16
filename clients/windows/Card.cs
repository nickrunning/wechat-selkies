using System;
using System.IO;
using System.Drawing;
using System.Windows.Forms;
using System.Threading.Tasks;
class Card : Form
{
    public readonly int W, H;
    readonly string kindTitle;
    Stream video;
    PictureBox image = new PictureBox { Dock = DockStyle.Fill, SizeMode = PictureBoxSizeMode.StretchImage };
    public Card(Program parent, Profile p, string id, int w, int h, string kind)
    {
        W = w;
        H = h;
        Icon = parent.Icon;
        Text = kind == "1" ? "朋友圈" : kind == "3" ? "设置" : "微信";
        kindTitle = Text;
        StartPosition = FormStartPosition.CenterParent;
        ClientSize = new Size(w, h);
        Controls.Add(image);
        string At(MouseEventArgs e, int b) =>
            id + " " + (e.X * w / Math.Max(image.Width, 1)) + " " + (e.Y * h / Math.Max(image.Height, 1)) + " " + b;
        image.MouseDown += (s, e) => parent.Send("down " + At(e, e.Button == MouseButtons.Right ? 3 : 1));
        image.MouseUp += (s, e) => parent.Send("up " + id);
        image.MouseMove += (s, e) =>
        {
            if (e.Button == MouseButtons.Left)
                parent.Send("drag " + At(e, 1));
        };
        MouseWheel += (s, e) => parent.Send("scroll " + At(e, e.Delta > 0 ? 4 : 5));
        Activated += (s, e) => parent.Send("focus " + id);
        FormClosing += (s, e) =>
        {
            if (e.CloseReason == CloseReason.UserClosing)
                parent.Send("close " + id);
        };
        Disposed += (s, e) =>
        {
            video?.Dispose();
            image.Image?.Dispose();
        };
        Shown += async delegate
        {
            while (!IsDisposed)
            {
                try
                {
                    using (video = await p.Open("video", id, kind == "1" ? 30 : 24))
                    {
                        if (IsDisposed)
                            return;
                        video.ReadTimeout = 4000;
                        await Task.Run(Read);
                    }
                }
                catch
                {
                    if (!IsDisposed)
                        Text = "正在重新连接…";
                }
                await Task.Delay(900);
            }
        };
    }
    void Read()
    {
        byte[] b = new byte[65536];
        int n, prev = 0;
        using (var frame = new MemoryStream())
        {
            while (!IsDisposed && (n = video.Read(b, 0, b.Length)) > 0)
            {
                for (int i = 0; i < n; i++)
                {
                    frame.WriteByte(b[i]);
                    if (frame.Length > 16000000)
                        return;
                    if (prev == 255 && b[i] == 217)
                    {
                        frame.Position = 0;
                        using (var source = Image.FromStream(frame))
                        {
                            var bmp = new Bitmap(source);
                            Invoke(new Action(() =>
                                              {
                                                  if (Text == "正在重新连接…")
                                                      Text = kindTitle;
                                                  var old = image.Image;
                                                  image.Image = bmp;
                                                  old?.Dispose();
                                              }));
                        }
                        frame.SetLength(0);
                    }
                    prev = b[i];
                }
            }
        }
    }
}
