#!/usr/bin/python3
"""Transport for the remote desktop. Exposes no Docker socket and accepts no shell commands."""

import json, os, socket, socketserver, ssl, sys, threading
import base64, hashlib, subprocess
from pathlib import Path

address = sys.argv[1]
user = sys.argv[2]
host, port = address.rsplit(":", 1)
host = host.strip("[]")
service = "local.selkies.WeChatLocal.remote"
account = hashlib.sha256((address + "\n" + user).encode()).hexdigest()


def stored():
    result = subprocess.run(
        [
            "/usr/bin/security",
            "find-generic-password",
            "-s",
            service,
            "-a",
            account,
            "-w",
        ],
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
    )
    if result.returncode:
        return "", ""
    return json.loads(base64.b64decode(result.stdout.strip()))


def remember(pin, secret):
    value = base64.b64encode(json.dumps([pin, secret]).encode())
    cmd = (
        f"add-generic-password -a {account} -s {service} -U -w ".encode()
        + value
        + b"\n"
    )
    subprocess.run(
        ["/usr/bin/security", "-i"],
        input=cmd,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        check=True,
    )
    if stored() != [pin, secret]:
        raise ValueError()


def connect(op, *args):
    raw = socket.create_connection((host, int(port)), timeout=7)
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
    ctx.check_hostname = False
    ctx.verify_mode = ssl.CERT_NONE
    sock = ctx.wrap_socket(raw, server_hostname=host)
    actual = hashlib.sha256(sock.getpeercert(binary_form=True)).hexdigest()
    if not pin and testing:
        print("trust " + actual)
        sys.exit(0)
    if not pin or actual != pin:
        raise ssl.SSLError("server identity changed")
    if not secret:
        raise PermissionError()
    sock.sendall((json.dumps([user, secret]) + "\n").encode())
    if sock.makefile("rb", buffering=0).readline(8) != b"OK\n":
        raise PermissionError()
    sock.settimeout(None)
    sock.sendall((json.dumps([op, *args]) + "\n").encode())
    return sock


def pump(src, dst):
    try:
        while data := src.recv(65536):
            dst.sendall(data)
    except OSError:
        pass
    finally:
        try:
            dst.shutdown(socket.SHUT_RDWR)
        except OSError:
            pass


class Local(socketserver.BaseRequestHandler):
    def handle(self):
        with connect("web") as upstream:
            threading.Thread(
                target=pump, args=(self.request, upstream), daemon=True
            ).start()
            pump(upstream, self.request)


class Listener(socketserver.ThreadingTCPServer):
    daemon_threads = True

    def handle_error(self, request, client_address):
        pass


def proxy(check=False):
    with Listener(("127.0.0.1", 0), Local) as listener:
        with connect("web") as s:
            s.settimeout(6)
            auth = base64.b64encode((user + ":" + secret).encode())
            s.sendall(
                b"GET / HTTP/1.1\r\nHost: localhost\r\nAuthorization: Basic "
                + auth
                + b"\r\nConnection: close\r\n\r\n"
            )
            if b" 200 " not in s.makefile("rb").readline(256):
                raise ValueError()
        if check:
            if save:
                remember(pin, secret)
            print("ok")
            return
        print(
            listener.server_address[1],
            base64.b64encode(secret.encode()).decode(),
            flush=True,
        )
        threading.Thread(target=listener.serve_forever, daemon=True).start()
        sys.stdin.buffer.read()


def wake_if_hidden(local_port):
    import urllib.request

    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    auth = base64.b64encode((user + ":" + secret).encode()).decode()

    def request(tool=None, **arguments):
        path = "tool" if tool else "desktop"
        body = (
            json.dumps(dict(name=tool, arguments=arguments)).encode() if tool else None
        )
        req = urllib.request.Request(
            f"http://127.0.0.1:{int(local_port)}/api/pelorus/" + path,
            body,
            {"Authorization": "Basic " + auth, "Content-Type": "application/json"},
        )
        with opener.open(req, timeout=3) as response:
            return json.load(response)

    desktop = request()
    if desktop["windows"]:
        return
    for panel in desktop["surfaces"]:
        if panel.get("title") != "面板":
            continue
        info = request("look", window=panel["id"])
        if 'button "wechat"' in info.get("text", "") and not request()["windows"]:
            request("key", keys="ctrl+alt+w")
        return


def dispatch(args):
    if args[0] == "wake":
        return wake_if_hidden(args[1])
    if args[0] == "check":
        return proxy(True)
    if args[0] == "proxy":
        return proxy()
    if args[0] == "upload":
        path = Path(args[1])
        directory = args[2]
        with (
            path.open("rb") as f,
            connect("upload", directory, path.name, os.fstat(f.fileno()).st_size) as s,
        ):
            while data := f.read(65536):
                s.sendall(data)
            if s.makefile("rb").readline(8) != b"OK\n":
                raise IOError()
        return
    if args[0] == "download":
        with connect(*args) as s:
            src = s.makefile("rb")
            size = int(src.readline(64))
            while size:
                data = src.read(min(65536, size))
                if not data:
                    raise IOError()
                sys.stdout.buffer.write(data)
                size -= len(data)
        return
    if args[0] in ("video", "windows"):
        s = connect(*args)

        def controls():
            try:
                while data := os.read(0, 4096):
                    s.sendall(data)
            finally:
                os._exit(0)

        threading.Thread(target=controls, daemon=True).start()
        with s:
            while data := s.recv(65536):
                sys.stdout.buffer.write(data)
                sys.stdout.buffer.flush()
        return
    if args[0] not in ("mkdir", "remove", "export", "drop"):
        raise ValueError()
    with connect(*args) as s:
        src = s.makefile("rb")
        if src.readline(128) != b"OK\n":
            raise IOError()
        sys.stdout.buffer.write(src.read())


if __name__ == "__main__":
    try:
        testing = sys.argv[3] == "check"
        pin, secret = stored()
        if testing:
            password, accepted, save = json.load(sys.stdin)
            if accepted and not pin:
                pin = accepted
            if password:
                secret = password
        dispatch(sys.argv[3:])
    except Exception as exc:
        print(type(exc).__name__, getattr(exc, "errno", None), file=sys.stderr)
        sys.exit(1)
