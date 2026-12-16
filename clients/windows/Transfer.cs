using System;
using System.IO;
using System.Linq;
using System.Windows.Forms;
using System.Threading.Tasks;
using System.Collections.Generic;
static class Transfer
{
    static bool busy;
    static async Task Check(Stream s)
    {
        if (await Profile.Line(s) != "OK")
            throw new IOException();
    }
    public static async void Drop(Program owner, Profile p, string[] paths, int x, int y)
    {
        if (busy || paths.Length == 0)
            return;
        busy = true;
        var root = "/tmp/mac-drop-" + Guid.NewGuid();
        try
        {
            using (var s = await p.Open("mkdir", root)) await Check(s);
            var args = new List<object> { "drop", x, y };
            for (int i = 0; i < paths.Length; i++)
            {
                var folder = root + "/" + i;
                using (var s = await p.Open("mkdir", folder)) await Check(s);
                var name = Path.GetFileName(paths[i]);
                using (var file = File.OpenRead(paths[i])) using (var s =
                                                                      await p.Open("upload", folder, name, file.Length))
                {
                    await file.CopyToAsync(s);
                    await Check(s);
                }
                args.Add(folder + "/" + name);
            }
            using (var s = await p.Open(args.ToArray())) await Check(s);
        }
        catch
        {
            MessageBox.Show(owner, "拖放失败，请将本地文件拖到微信输入框。");
        }
        finally
        {
            busy = false;
            await Task.Delay(60000);
            try
            {
                using (var s = await p.Open("remove", root)) await Check(s);
            }
            catch
            {
            }
        }
    }
    public static async void Export(Program owner, Profile p)
    {
        if (busy || Control.MouseButtons != MouseButtons.Left)
            return;
        busy = true;
        var dir = Path.Combine(Path.GetTempPath(), "WeChatRemote-" + Guid.NewGuid());
        try
        {
            string path;
            using (var s = await p.Open("export"))
            {
                await Check(s);
                path = await new StreamReader(s).ReadLineAsync();
            }
            if (string.IsNullOrEmpty(path) || !path.StartsWith("/config/xwechat_files/"))
                return;
            var name = Path.GetFileName(path);
            if (name.IndexOfAny(Path.GetInvalidFileNameChars()) >= 0 || name == "." || name == "..")
                return;
            Directory.CreateDirectory(dir);
            var dest = Path.Combine(dir, name);
            using (var s = await p.Open("download", path)) using (
                var file = File.Open(dest, FileMode.CreateNew, FileAccess.Write))
            {
                var size = long.Parse(await Profile.Line(s));
                await s.CopyToAsync(file);
                if (file.Length != size)
                    throw new IOException();
            }
            while (Control.MouseButtons == MouseButtons.Left && owner.Bounds.Contains(Cursor.Position))
                await Task.Delay(25);
            owner.Send("export finish");
            if (Control.MouseButtons == MouseButtons.Left)
                owner.DoDragDrop(new DataObject(DataFormats.FileDrop, new[] { dest }), DragDropEffects.Copy);
        }
        catch
        {
        }
        finally
        {
            busy = false;
            try
            {
                Directory.Delete(dir, true);
            }
            catch
            {
            }
        }
    }
}
