"""Resolve the active WeChat XDND offer; never use the general clipboard."""

import os, sys, time, ctypes as c, subprocess
from pathlib import Path
from urllib.parse import urlsplit, unquote

os.environ["DISPLAY"] = ":20"
X = c.CDLL("libX11.so.6")
L, I, P, S = c.c_ulong, c.c_int, c.c_void_p, c.c_char_p


def fn(name, result, *params):
    f = getattr(X, "X" + name)
    f.restype = result
    f.argtypes = list(params)
    return f


d = fn("OpenDisplay", P, S)(None)
if not d:
    sys.exit(1)


def atom(name):
    return fn("InternAtom", L, P, S, I)(d, name, 0)


sel = atom(b"XdndSelection")
owner = fn("GetSelectionOwner", L, P, L)
active = int(subprocess.check_output(["xdotool", "getactivewindow"]))
rows = subprocess.check_output(["wmctrl", "-lxG"], text=True).splitlines()
if not any(
    len(f) == 9
    and int(f[0], 16) == active
    and f[6] == "wechat.wechat"
    and f[8] == "微信"
    for f in (r.split(None, 8) for r in rows)
):
    sys.exit(1)
# Qt requires the requestor to belong to the active drop target.
child = fn("CreateSimpleWindow", L, P, L, I, I, I, I, I, L, L)(
    d, active, -10, -10, 1, 1, 0, 0, 0
)
prop = atom(b"WECHAT_MAC_EXPORT")
mime = atom(b"text/uri-list")
deadline = time.monotonic() + 0.65
while time.monotonic() < deadline:
    if owner(d, sel):
        fn("ConvertSelection", I, P, L, L, L, L, L)(d, sel, mime, prop, child, 0)
        buf = c.create_string_buffer(192)
        fn("NextEvent", I, P, P)(d, buf)
        t = L()
        fmt = I()
        n = L()
        a = L()
        p = P()
        fn("GetWindowProperty", I, P, L, L, L, L, I, L, P, P, P, P, P)(
            d,
            child,
            prop,
            0,
            8192,
            1,
            0,
            c.byref(t),
            c.byref(fmt),
            c.byref(n),
            c.byref(a),
            c.byref(p),
        )
        if fmt.value == 8 and n.value and not a.value:
            for line in c.string_at(p, n.value).decode().splitlines():
                uri = urlsplit(line)
                if uri.scheme != "file" or uri.netloc not in ("", "localhost"):
                    continue
                path = Path(unquote(uri.path)).resolve()
                if (
                    path.is_relative_to("/config/xwechat_files")
                    and path.is_file()
                    and "\n" not in str(path)
                ):
                    print(path)
                    sys.exit(0)
            break
    time.sleep(0.02)
sys.exit(1)
