# 实验性桌面客户端

[English](#english)

微信仍运行在 Selkies 容器内。Mac 和 Windows 客户端用系统窗口显示远程画面，可拆出部分弹窗、转发鼠标事件、拖入本地附件和拖出已下载文件。浏览器部署的 3000/3001 端口不能直接用作客户端地址。

## 单独启动测试实例

以下命令从仓库根目录执行。示例使用独立的空数据卷、911:911 和精简镜像，首次需要登录微信。请勿把正在使用的配置目录或旧数据卷挂入测试实例。

```bash
cd clients/bridge
read -rs -p 'Password: ' PASSWORD
echo
export PASSWORD
docker compose up -d
docker compose exec desktop openssl x509 -in /state/server.pem -noout -fingerprint -sha256
```

默认地址为 `127.0.0.1:19301`，用户名为 `abc`。跨机器连接时，启动前将 `DESKTOP_BIND` 设为服务器的可信局域网或 VPN 地址，并限制允许访问的客户端。不要将端口暴露到公网。首次连接时核对指纹。请保留存有证书的 identity 卷，勿分享私钥。退出桌面客户端不会停止容器。可在同一终端中运行 `docker compose down` 停止示例，保留数据卷。

该服务使用与 Web 相同的账号和密码，能控制整个远程桌面、访问微信附件。只适合单个受信用户。客户端连接期间会调整显示分辨率并隐藏桌面面板，请勿同时使用多个客户端控制同一个桌面。上传文件可能暂存在容器的 /tmp 中。输入法定位会在本机短暂读取输入区像素来查找光标。显示主题、缩放及微信升级可能影响定位。弹窗依赖 X11、FFmpeg 和当前微信的窗口行为，部分页面会保持内嵌。

## 构建和连接

在仓库根目录分别运行以下命令，产物写入 `clients/dist/`。

- macOS 14.4 及以上，安装 Xcode 命令行工具，确保 `/usr/bin/python3` 可用。执行 `bash clients/macos/build.sh` 构建 Intel x86_64 和 Apple Silicon arm64 通用 ZIP。解压后打开应用，按 ⌘, 配置连接。密码保存在钥匙串。应用使用本地临时签名，未公证。
- Windows 需要 .NET Framework 4.8 和 Edge WebView2 Runtime。构建机需要 .NET SDK、Bash、ZIP、NSIS。执行 `bash clients/windows/build.sh` 生成 x86 和 x64 的便携 ZIP 与安装 EXE。完整解压到 Windows 本地磁盘或安装后运行，按 Ctrl+, 配置。密码由 Windows DPAPI 保护。两个架构共用安装路径，不建议并行安装。详见[操作说明](windows/README.md)。

## English

The desktop clients display WeChat running inside Selkies. They support separate windows for some dialogs, mouse forwarding and file drag and drop. Use the optional bridge in this directory. The standard HTTP and HTTPS ports cannot serve this protocol.

Run the shell commands above from the repository root. The example starts a separate minimal container with empty volumes and UID/GID 911:911. Do not mount an existing profile. Keep the password in the environment for Compose commands. The default endpoint is `127.0.0.1:19301` and the username is `abc`. To connect from another computer, set `DESKTOP_BIND` to a private LAN or VPN address before starting Compose. Restrict access to trusted clients and keep the port off the public internet. Compare the SHA-256 fingerprint before connecting and retain the identity volume. Run `docker compose down` in the same shell to stop the example without deleting the volumes.

The bridge uses the Web login credentials and grants full desktop control and attachment access. Use one trusted client at a time. The client changes the remote resolution and hides desktop panels. Uploaded files may remain in the container's temporary directory. IME placement samples the local input area for the caret and can vary with theme, scaling and WeChat version. Separate windows depend on X11 and FFmpeg. Some dialogs remain embedded.

From the repository root, build into `clients/dist/`:

- `bash clients/macos/build.sh` on macOS with Xcode Command Line Tools builds an ad hoc signed, unnotarized universal ZIP for macOS 14.4+ (arm64 and x86_64). The helper requires `/usr/bin/python3`. Use Command+comma to configure the connection. Passwords are stored in Keychain.
- `bash clients/windows/build.sh` needs Bash, the .NET SDK, ZIP and NSIS. It builds portable ZIPs and per-user installers for x86 and x64. Install one architecture at a time or extract the complete ZIP to a local Windows drive. Requires .NET Framework 4.8 and WebView2 Runtime. Use Ctrl+comma to configure the connection. Passwords are protected with DPAPI.
