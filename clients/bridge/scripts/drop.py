"""Offer local files to the WeChat X11 window using XDND, without touching the clipboard."""

import ctypes as c
import os, sys, time, select
from pathlib import Path

X = c.CDLL("libX11.so.6")
L, I, P, S = c.c_ulong, c.c_int, c.c_void_p, c.c_char_p


def fn(name, result, *params):
    f = getattr(X, "X" + name)
    f.restype = result
    f.argtypes = list(params)
    return f


d = fn("OpenDisplay", P, S)(b":20")
if not d:
    sys.exit("no display")
root = fn("DefaultRootWindow", L, P)(d)
source = fn("CreateSimpleWindow", L, P, L, I, I, I, I, I, L, L)(
    d, root, -10, -10, 1, 1, 0, 0, 0
)


def atom(s):
    return fn("InternAtom", L, P, S, I)(d, s.encode(), 0)


class Message(c.Structure):
    _fields_ = [
        ("type", I),
        ("serial", L),
        ("sent", I),
        ("display", P),
        ("win", L),
        ("kind", L),
        ("format", I),
        ("data", L * 5),
    ]


class Request(c.Structure):
    _fields_ = Message._fields_[:4] + [
        (s, L) for s in ("owner", "requestor", "selection", "target", "prop", "time")
    ]


class Notify(c.Structure):
    _fields_ = Message._fields_[:4] + Request._fields_[5:]


def send(win, event):
    fn("SendEvent", I, P, L, I, L, P)(d, win, 0, 0, c.byref(event))
    fn("Flush", I, P)(d)


def message(name, *data):
    send(
        target,
        Message(33, 0, 1, d, target, atom("Xdnd" + name), 32, (L * 5)(source, *data)),
    )


target, x, y = map(int, sys.argv[1:4])
if not target:
    import subprocess

    rows = subprocess.check_output(["wmctrl", "-lxG"], text=True).splitlines()
    active = int(subprocess.check_output(["xdotool", "getactivewindow"]))
    for row in rows:
        f = row.split(None, 8)
        if (
            len(f) == 9
            and f[6] == "wechat.wechat"
            and f[8] == "微信"
            and int(f[0], 16) == active
            and f[2:4] == ["0", "0"]
            and x < int(f[4])
            and y < int(f[5])
        ):
            target = active
            break
    if not target:
        sys.exit(2)
paths = sys.argv[4:]
content = ("\r\n".join(Path(p).as_uri() for p in paths) + "\r\n").encode()
mime = atom("text/uri-list")
selection = atom("XdndSelection")
fn("SetSelectionOwner", I, P, L, L, L)(d, selection, source, 0)
message("Enter", 5 << 24, mime)
message("Position", 0, (x << 16) | y, 0, atom("XdndActionCopy"))
fd = fn("ConnectionNumber", I, P)(d)
buf = c.create_string_buffer(192)
deadline = time.monotonic() + 4
accepted = served = False
while time.monotonic() < deadline:
    if not fn("Pending", I, P)(d) and not select.select([fd], [], [], 0.1)[0]:
        continue
    fn("NextEvent", I, P, P)(d, buf)
    ev = Message.from_buffer(buf)
    if ev.type == 33 and ev.kind == atom("XdndStatus") and not accepted:
        accepted = bool(ev.data[1] & 1)
        if not paths or not accepted:
            message("Leave")
            sys.exit(0 if accepted else 2)
        message("Drop", 0, 0)
    elif ev.type == 30:
        r = Request.from_buffer(buf)
        prop = 0
        if r.target == mime and r.selection == selection:
            prop = r.prop or mime
            fn("ChangeProperty", I, P, L, L, L, I, I, S, I)(
                d, r.requestor, prop, mime, 8, 0, content, len(content)
            )
            served = True
        send(
            r.requestor,
            Notify(31, 0, 1, d, r.requestor, r.selection, r.target, prop, r.time),
        )
    elif ev.type == 33 and ev.kind == atom("XdndFinished"):
        sys.exit(0 if served and ev.data[1] & 1 else 3)
message("Leave")
sys.exit(4)
