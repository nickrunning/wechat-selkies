using System;
using System.Net;
using System.Net.Sockets;
using System.Net.Security;
using System.Text;
using System.IO;
using System.Security.Cryptography;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using System.Threading;

class Profile
{
    public string Host, User, Pin, Protected;
    public int Port;
    public static string Home =
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "WeChatRemote");
    static string FileName => Path.Combine(Home, "profile.json");
    public string Password() => Encoding.UTF8.GetString(ProtectedData.Unprotect(Convert.FromBase64String(Protected),
                                                                                null, DataProtectionScope.CurrentUser));
    public void Set(string password) => Protected = Convert.ToBase64String(
        ProtectedData.Protect(Encoding.UTF8.GetBytes(password), null, DataProtectionScope.CurrentUser));
    public static Profile Load()
    {
        try
        {
            return new JavaScriptSerializer().Deserialize<Profile>(File.ReadAllText(FileName));
        }
        catch
        {
            return null;
        }
    }
    public void Save()
    {
        Directory.CreateDirectory(Home);
        File.WriteAllText(FileName, new JavaScriptSerializer().Serialize(this));
    }
    public override string ToString() => Host.Contains(":") ? "[" + Host + "]:" + Port : Host + ":" + Port;
    public static async Task Send(Stream s, object data)
    {
        var b = Encoding.UTF8.GetBytes(new JavaScriptSerializer().Serialize(data) + "\n");
        await s.WriteAsync(b, 0, b.Length).ConfigureAwait(false);
    }
    public static async Task<string> Line(Stream s)
    {
        var b = new byte[1];
        var text = "";
        while (await s.ReadAsync(b, 0, 1).ConfigureAwait(false) > 0)
        {
            if (b[0] == 10)
                return text;
            if (text.Length > 64)
                break;
            text += (char)b[0];
        }
        throw new IOException("服务端响应异常");
    }
    public async Task<SslStream> Open(params object[] command)
    {
        var tcp = new TcpClient();
        using (var limit = new CancellationTokenSource(10000)) using (limit.Token.Register(() => tcp.Close()))
        {
            try
            {
                await tcp.ConnectAsync(Host, Port).ConfigureAwait(false);
                tcp.NoDelay = true;
                string fingerprint = null;
                var tls = new SslStream(
                    tcp.GetStream(), false,
                    (sender, cert, chain, err) =>
                    {
                        if (cert == null)
                            return false;
                        using (var sha = SHA256.Create()) fingerprint =
                            BitConverter.ToString(sha.ComputeHash(cert.GetRawCertData())).Replace("-", "");
                        return command.Length == 0 || fingerprint == Pin;
                    });
                await tls.AuthenticateAsClientAsync(Host).ConfigureAwait(false);
                if (command.Length == 0)
                {
                    Pin = fingerprint;
                    tls.Dispose();
                    return null;
                }
                await Send(tls, new[] { User, Password() }).ConfigureAwait(false);
                if (await Line(tls).ConfigureAwait(false) != "OK")
                    throw new UnauthorizedAccessException("用户名或密码不正确");
                await Send(tls, command).ConfigureAwait(false);
                return tls;
            }
            catch
            {
                tcp.Close();
                throw;
            }
        }
    }
}
sealed class Tunnel : IDisposable
{
    readonly TcpListener local = new TcpListener(IPAddress.Loopback, 0);
    readonly CancellationTokenSource stop = new CancellationTokenSource();
    readonly Profile profile;
    public string Url;
    public Tunnel(Profile p)
    {
        profile = p;
        local.Start();
        Url = "http://127.0.0.1:" + ((IPEndPoint)local.LocalEndpoint).Port + "/";
        _ = Task.Run(Listen);
    }
    async Task Listen()
    {
        while (!stop.IsCancellationRequested)
        {
            try
            {
                var c = await local.AcceptTcpClientAsync();
                _ = Relay(c);
            }
            catch
            {
                break;
            }
        }
    }
    async Task Relay(TcpClient c)
    {
        try
        {
            using (c) using (stop.Token.Register(() => c.Close())) using (var s = await profile.Open("web"))
            {
                var n = c.GetStream();
                await Task.WhenAny(n.CopyToAsync(s), s.CopyToAsync(n));
            }
        }
        catch
        {
        }
    }
    public void Dispose()
    {
        stop.Cancel();
        local.Stop();
    }
}
