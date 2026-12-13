# Host file transfer and chat migration

[中文说明](#中文说明)

Two small host-side scripts in [`tools/`](../tools) move files between the Docker host and WeChat, without the browser. They rely on the `/config` bind mount, `docker exec` (xdotool) and the `/api/pelorus/` desktop API.

## Requirements

- The container runs with `/config` bind-mounted from the host (for example, `./config:/config`).
- WeChat is logged in, and the host has `bash`, `curl`, `python3` and `docker`.
- Run the scripts from the directory that holds `docker-compose.yml`, `.env` and `config/`, or set `WX_DIR`.

| Variable | Default | Meaning |
| --- | --- | --- |
| `WX_DIR` | `.` | Directory holding `.env` and `config/` |
| `WX_CONFIG` | `$WX_DIR/config` | Host path mounted at `/config` |
| `WX_URL` | `https://127.0.0.1:3001` | Desktop URL (only `wx-upload`) |
| `WX_USER` / `WX_PASSWORD` | `CUSTOM_USER` / `PASSWORD` from `.env` | Web login (only `wx-upload`) |
| `WX_CONTAINER` | `wechat-selkies` | Container name (only `wx-upload`) |

## Host → WeChat: `tools/wx-upload`

```bash
# Stage a file in the open chat's input box, then press 发送 yourself
tools/wx-upload --to 文件传输助手 ~/Documents/report.pdf

# Attach several files and send them
tools/wx-upload --to 文件传输助手 --send report.pdf "notes 2.docx"
```

The script sends to the chat that is **currently open** in WeChat. With `--to NAME`, it exits with status 2 unless the open chat's title starts with `NAME`, so a file never goes to the wrong chat. The file is copied to `config/Desktop/outbox/` and attached through WeChat's own 发送文件 dialog. The button position comes from the accessibility tree and is scaled by the window's `scale`, so it works at any browser resolution.

Pasting a `text/uri-list` clipboard does not attach files in the WeChat Linux client, so the script uses the dialog instead.

## WeChat → host: `tools/wx-download`

```bash
tools/wx-download                  # everything → ~/Downloads/WeChat
tools/wx-download ~/Desktop 60     # files changed in the last 60 minutes → ~/Desktop
```

It copies received and sent files from `config/xwechat_files/<wxid>/msg/file` and `msg/video`, skipping files already copied. A file appears there only after WeChat has downloaded it, so click large files in the chat first. Images are stored as encrypted `.dat` files and are skipped. To export an image, right-click it, choose 另存为 and save to `/config/Desktop/inbox`. The next run copies everything in `inbox` as well.

## Chat history migration (phone → PC) behind Docker NAT

WeChat's 迁移到电脑 needs the phone to open a TCP connection to the PC client. On a bridged Docker network, and on Docker Desktop or OrbStack even with `network_mode: host`, the client only knows its internal address (for example `192.168.117.2`). It advertises that address to the phone, which cannot reach it, and the import hangs on 正在准备导入.

During the import, WeChat listens on **TCP 8015**. To make it reachable while you migrate:

1. Publish the port on the host's LAN address and recreate the container:
   ```yaml
       ports:
         - "<host-LAN-IP>:8015:8015"
   ```
2. Add the host's LAN IP as a secondary address inside the container, so WeChat advertises it to the phone. This uses a throwaway helper container, so `wechat-selkies` itself needs no extra capabilities:
   ```bash
   docker run --rm --net container:wechat-selkies --cap-add NET_ADMIN alpine:3.20 \
     ip addr add <host-LAN-IP>/32 dev eth0
   ```
   The address is not persistent and goes away when the container restarts. Outbound traffic keeps using the original address.
3. Put the phone on the same Wi-Fi as the host and start 我 → 设置 → 聊天 → 聊天记录迁移与备份 → 迁移 → 迁移到电脑.
4. After the migration, remove the `8015` mapping and recreate the container. Recreating the container asks you to confirm login on the phone again.

On a Linux host with a macvlan or bridged network that gives the container a real LAN address, none of this is needed.

---

## 中文说明

`tools/` 下的两个宿主机脚本，通过 `/config` 挂载、`docker exec`（xdotool）和 `/api/pelorus/` 在宿主机与微信之间传文件，无需打开浏览器。

- **上传**：`tools/wx-upload --to 文件传输助手 [--send] 文件...` 会把文件复制到 `config/Desktop/outbox/`，再通过微信的“发送文件”对话框附加到**当前打开**的会话。`--to` 用于核对会话标题，不匹配时退出（状态码 2）。不加 `--send` 时只放进输入框，由你手动发送。
- **下载**：`tools/wx-download [目标目录] [分钟数]` 把 `xwechat_files/*/msg/file` 与 `msg/video` 中的文件复制到宿主机（默认 `~/Downloads/WeChat`）。大文件需先在聊天中点击下载。图片以加密的 `.dat` 存储，请右键“另存为”到 `/config/Desktop/inbox`，脚本会一并复制。
- **聊天记录迁移**：在 Docker NAT（包括 Docker Desktop、OrbStack 的 host 网络）下，微信向手机通告的是容器内网地址，导致迁移卡在“正在准备导入”。迁移期间微信监听 TCP 8015。可按上文步骤，把宿主机局域网 IP 的 8015 端口映射到容器，并用临时辅助容器给容器的 `eth0` 添加该 IP（`/32`）。迁移完成后删除映射并重建容器。
