using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
using System.Threading.Tasks;
partial class Program
{
    int scanGeneration;
    async void Locate(int id)
    {
        int token = ++scanGeneration;
        try
        {
            for (int attempt = 0; attempt < 8; attempt++)
            {
                await Task.Delay(95);
                if (token != scanGeneration || epoch != id || !ContainsFocus || !Visible || top == 0 || web == null ||
                    !web.Visible)
                    return;
                int w = viewport.Width - 322, h = 254;
                if (w < 20 || viewport.Height < 300)
                    return;
                var origin = viewport.PointToScreen(new Point(300, viewport.Height - 300));
                using (var bmp = new Bitmap(w, h, PixelFormat.Format32bppRgb))
                {
                    using (var g = Graphics.FromImage(bmp)) g.CopyFromScreen(origin, Point.Empty, bmp.Size);
                    var pt = FindCaret(bmp);
                    if (pt == null)
                        continue;
                    int x = pt.Value.X + 300, y = pt.Value.Y + viewport.Height - 300 + top;
                    await web.ExecuteScriptAsync("window.placeCaret?.(" + x + "," + y + ")");
                    if (attempt >= 2)
                        return;
                }
            }
        }
        catch (InvalidOperationException)
        {
        }
        catch (System.ComponentModel.Win32Exception)
        {
        }
        catch (COMException)
        {
        }
        catch (ExternalException)
        {
        }
    }
    static Point? FindCaret(Bitmap bmp)
    {
        int w = bmp.Width, h = bmp.Height;
        var data = bmp.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.ReadOnly, PixelFormat.Format32bppRgb);
        var p = new byte[data.Stride * h];
        try
        {
            Marshal.Copy(data.Scan0, p, 0, p.Length);
        }
        finally
        {
            bmp.UnlockBits(data);
        }
        bool green(int i) => p[i + 1] > 110 && p[i + 1] - p[i + 2] > 34 && p[i + 1] - p[i] > 10;
        for (int y = h - 2; y >= 13; y--)
            for (int x = 5; x < w - 5; x++)
            {
                int i = y * data.Stride + x * 4;
                if (!green(i) || green(i + data.Stride) || green(i - 20) || green(i + 20))
                    continue;
                int n = 1;
                while (n <= y && n <= 27 && green(i - n * data.Stride))
                    n++;
                if (n >= 13 && n <= 27)
                    return new Point(x, y + 1);
            }
        return null;
    }
}
