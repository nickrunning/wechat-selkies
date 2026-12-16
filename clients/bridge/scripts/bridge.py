"""Private, password-authenticated transport for one WeChat desktop. Runs as UID 911."""

import hmac, json, os, re, shutil, socket, socketserver, ssl, subprocess, threading
from pathlib import Path

os.environ.update(DISPLAY=":20", HOME="/config")
SCRIPTS = Path(__file__).parent


def pump(src, dst):
    try:
        while chunk := src.recv(65536):
            dst.sendall(chunk)
    except OSError:
        pass
    finally:
        try:
            dst.shutdown(socket.SHUT_WR)
        except OSError:
            pass


def temporary(p):
    if not re.fullmatch(r"/tmp/mac-drop-[0-9a-fA-F-]{36}(/\d+)?", p):
        raise ValueError()
    path = Path(p)
    if path.resolve() != path:
        raise ValueError("unexpected upload path")
    return path


def download(p):
    path = Path(p).resolve(strict=True)
    if not path.is_relative_to("/config/xwechat_files") or not path.is_file():
        raise ValueError()
    return path


class Bridge(socketserver.BaseRequestHandler):
    def handle(self):
        self.request.settimeout(10)
        with self.server.context.wrap_socket(self.request, server_side=True) as sock:
            stream = sock.makefile("rb", buffering=0)
            credentials = json.loads(stream.readline(4096))
            user, password = credentials
            if not (
                hmac.compare_digest(
                    user.encode(), os.environ.get("CUSTOM_USER", "abc").encode()
                )
                and hmac.compare_digest(
                    password.encode(), os.environ["PASSWORD"].encode()
                )
            ):
                sock.sendall(b"NO\n")
                return
            sock.sendall(b"OK\n")
            op, *args = json.loads(stream.readline(65536))
            sock.settimeout(None)
            if op == "web":
                with socket.create_connection(("127.0.0.1", 3000), 5) as upstream:
                    upstream.settimeout(None)
                    threading.Thread(
                        target=pump, args=(sock, upstream), daemon=True
                    ).start()
                    pump(upstream, sock)
                return
            if op == "mkdir":
                temporary(args[0]).mkdir(mode=0o700)
            elif op == "remove":
                shutil.rmtree(temporary(args[0]))
            elif op == "upload":
                folder, name, length = args
                if (
                    not isinstance(length, int)
                    or length < 0
                    or Path(name).name != name
                    or name in ("", ".", "..")
                ):
                    raise ValueError()
                with (temporary(folder) / name).open("xb") as out:
                    while length > 0:
                        data = stream.read(min(length, 65536))
                        if not data:
                            return
                        out.write(data)
                        length -= len(data)
            elif op == "download":
                path = download(args[0])
                with path.open("rb") as f:
                    sock.sendall((str(os.fstat(f.fileno()).st_size) + "\n").encode())
                    while data := f.read(65536):
                        sock.sendall(data)
                return
            else:
                if op == "windows":
                    cmd = [
                        "python3",
                        "-u",
                        str(SCRIPTS / "windows.py"),
                        str(int(args[0])),
                        str(int(args[1])),
                    ]
                elif op == "video":
                    wid, rate = args
                    if not re.fullmatch("0x[0-9a-fA-F]+", wid):
                        raise ValueError()
                    cmd = [
                        "ffmpeg",
                        "-nostdin",
                        "-v",
                        "error",
                        "-f",
                        "x11grab",
                        "-draw_mouse",
                        "0",
                        "-window_id",
                        wid,
                        "-framerate",
                        str(min(int(rate), 30)),
                        "-i",
                        ":20",
                        "-c:v",
                        "mjpeg",
                        "-q:v",
                        "3",
                        "-threads",
                        "1",
                        "-f",
                        "image2pipe",
                        "pipe:1",
                    ]
                elif op == "drop":
                    for path in args[2:]:
                        temporary(str(Path(path).parent))
                    cmd = [
                        "timeout",
                        "6",
                        "python3",
                        str(SCRIPTS / "drop.py"),
                        "0",
                        str(int(args[0])),
                        str(int(args[1])),
                        *args[2:],
                    ]
                elif op == "export":
                    cmd = ["timeout", "2", "python3", str(SCRIPTS / "export.py")]
                else:
                    return
                if op in ("drop", "export"):
                    result = subprocess.run(
                        cmd, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL
                    )
                    if not result.returncode:
                        sock.sendall(b"OK\n" + result.stdout)
                    return
                with subprocess.Popen(
                    cmd,
                    stdin=subprocess.PIPE,
                    stdout=subprocess.PIPE,
                    stderr=subprocess.DEVNULL,
                    bufsize=0,
                ) as p:

                    def control():
                        try:
                            while data := stream.read(4096):
                                if op == "windows":
                                    p.stdin.write(data)
                        finally:
                            if p.poll() is None:
                                p.terminate()

                    threading.Thread(target=control, daemon=True).start()
                    try:
                        while data := p.stdout.read(65536):
                            sock.sendall(data)
                    finally:
                        if p.poll() is None:
                            p.terminate()
                return
            sock.sendall(b"OK\n")


class Server(socketserver.ThreadingTCPServer):
    allow_reuse_address = True
    daemon_threads = True

    def handle_error(self, request, client_address):
        pass


if __name__ == "__main__":
    if not os.environ.get("PASSWORD"):
        raise SystemExit("PASSWORD is required")
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain("/run/wx/server.pem", "/run/wx/server.key")
    context.minimum_version = ssl.TLSVersion.TLSv1_2
    with Server(("0.0.0.0", 19301), Bridge) as server:
        server.context = context
        server.serve_forever()
