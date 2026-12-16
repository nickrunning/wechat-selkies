# 微信远程 Windows 测试版

适用于 Windows 10/11，提供 x64 和 x86 两种构建，需 .NET Framework 4.8 和 Microsoft Edge WebView2 运行时。便携版请完整解压文件夹后运行 WeChatRemote.exe。安装版按当前用户安装，支持从系统设置卸载。

在「连接 → 远程连接设置」填写微信桥接服务的主机和端口、用户名、密码。首次连接请核对服务器指纹。服务端须运行本项目 ../bridge/scripts/bridge.py，普通网页端口和 Docker 管理端口不适用。密码由当前 Windows 用户的 DPAPI 保护。便携版与安装版共用 %LOCALAPPDATA%\WeChatRemote 下的连接资料和浏览器数据，卸载保留这些资料。

Ctrl+, 打开设置，Ctrl+R 重连。关闭主窗口收至托盘，彻底退出请选择「连接 → 退出」。同一远程微信建议一次只开一个客户端，避免两个窗口管理器同时改变远程分辨率。拖入文件只进入微信确认流程。拖出时按住鼠标等待文件准备好。托盘新消息提醒依赖远端页面标题提供未读信息。

在 Mac 上安装 .NET SDK、NSIS 和 zip，运行 bash clients/windows/build.sh 生成 clients/dist 下的四个包。修改远程协议后请同步检查 Transport.cs 与 ../bridge/scripts/bridge.py。
