using System;
using System.Windows.Forms;
using System.Drawing;
using System.Threading.Tasks;
class Setup : Form
{
    TextBox address = new TextBox(), user = new TextBox(), pass = new TextBox { UseSystemPasswordChar = true };
    Label status = new Label { ForeColor = Color.Firebrick };
    Button ok = new Button { Text = "验证并连接" };
    public Profile Result;
    public Setup(Profile old)
    {
        Text = "远程连接设置";
        ClientSize = new Size(436, 343);
        Font = new Font("Microsoft YaHei UI", 10);
        BackColor = Color.White;
        FormBorderStyle = FormBorderStyle.FixedDialog;
        StartPosition = FormStartPosition.CenterScreen;
        MaximizeBox = false;
        MinimizeBox = false;
        Controls.Add(new Label { Text = "连接远程微信", Font = new Font(Font.FontFamily, 16, FontStyle.Bold),
                                 AutoSize = true, Location = new Point(24, 20) });
        int i = 0;
        foreach (var box in new[] { address, user, pass })
        {
            Controls.Add(new Label { Text = new[] { "服务地址", "用户名", "密码" }[i],
                                     Location = new Point(26, 84 + i * 48), AutoSize = true });
            box.SetBounds(114, 80 + i++ * 48, 290, 28);
            Controls.Add(box);
        }
        user.Text = old?.User ?? "abc";
        address.Text = old?.ToString() ?? "";
        status.SetBounds(26, 220, 385, 55);
        status.Text = "地址格式为 主机名或 IP:端口" + (old == null ? "" : "，同一账号留空密码可沿用原密码");
        status.ForeColor = Color.DimGray;
        Controls.Add(status);
        ok.SetBounds(264, 283, 140, 38);
        ok.BackColor = Color.SeaGreen;
        ok.ForeColor = Color.White;
        ok.FlatStyle = FlatStyle.Flat;
        Controls.Add(ok);
        AcceptButton = ok;
        ok.Click += async delegate
        {
            ok.Enabled = false;
            try
            {
                if (!Uri.TryCreate("tcp://" + address.Text.Trim(), UriKind.Absolute, out var uri) || uri.Port < 1 ||
                    uri.UserInfo != "" || uri.AbsolutePath != "/" || uri.Query != "" || uri.Fragment != "" ||
                    string.IsNullOrWhiteSpace(user.Text))
                    throw new Exception("请输入正确的主机、端口和用户名");
                var p = new Profile { Host = uri.DnsSafeHost, Port = uri.Port, User = user.Text.Trim() };
                bool same = p.ToString() == old?.ToString();
                if (pass.Text != "")
                    p.Set(pass.Text);
                else if (same && old.User == p.User)
                    p.Protected = old.Protected;
                else
                    throw new Exception("请输入密码");
                status.Text = "正在验证服务…";
                await p.Open();
                if (same && p.Pin != old.Pin)
                    throw new Exception("服务器身份已变化，连接已停止。请核实服务端。");
                if (!same && MessageBox.Show(this, "请核对 " + p + " 的服务器 SHA-256 指纹后再连接。\n\n" + p.Pin,
                                             "首次连接", MessageBoxButtons.YesNo, MessageBoxIcon.Question,
                                             MessageBoxDefaultButton.Button2) != DialogResult.Yes)
                    return;
                using (await p.Open("web"))
                {
                }
                if (IsDisposed)
                    return;
                p.Save();
                Result = p;
                DialogResult = DialogResult.OK;
            }
            catch (Exception e)
            {
                status.ForeColor = Color.Firebrick;
                status.Text = e.Message;
            }
            finally
            {
                ok.Enabled = true;
            }
        };
    }
}
