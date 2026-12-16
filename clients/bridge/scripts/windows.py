"""Watch the local X11 desktop while the desktop client holds stdin open."""

import re, os, select, subprocess, sys, time

os.environ["DISPLAY"] = ":20"

# One X connection for the lifetime of the viewer. xdotool click waits 100ms.
from ctypes import CDLL, c_void_p, c_int, c_uint, c_ulong

x11 = CDLL("libX11.so.6")
xt = CDLL("libXtst.so.6")
x11.XOpenDisplay.restype = c_void_p
display = x11.XOpenDisplay(None)
while not display:
    time.sleep(0.2)
    display = x11.XOpenDisplay(None)
xt.XTestFakeMotionEvent.argtypes = [c_void_p, c_int, c_int, c_int, c_ulong]
xt.XTestFakeButtonEvent.argtypes = [c_void_p, c_uint, c_int, c_ulong]
x11.XFlush.argtypes = [c_void_p]

# Wake immediately on popup creation instead of waiting for the periodic scan.
from ctypes import create_string_buffer

x11.XDefaultRootWindow.argtypes = [c_void_p]
x11.XDefaultRootWindow.restype = c_ulong
x11.XSelectInput.argtypes = [c_void_p, c_ulong, c_ulong]
x11.XConnectionNumber.argtypes = [c_void_p]
x11.XPending.argtypes = [c_void_p]
x11.XNextEvent.argtypes = [c_void_p, c_void_p]
x11.XSelectInput(display, x11.XDefaultRootWindow(display), 1 << 19)
x11.XFlush(display)
xfd = x11.XConnectionNumber(display)
event = create_string_buffer(192)


def button(b, pressed):
    xt.XTestFakeButtonEvent(display, b, int(pressed), 0)
    x11.XFlush(display)


def run(*args):
    return subprocess.run(
        list(map(str, args)),
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
        encoding="utf8",
        errors="replace",
    ).stdout.strip()


def move(wid, x, y, w, h):
    run("wmctrl", "-ir", wid, "-e", f"0,{x},{y},{w},{h}")


def place_popup(wid, x, y, w, h):
    # Reserve the top of the desktop for client-side window controls.
    if (
        y >= 41
        and (x >= 61 or y >= 99)
        and x >= 0
        and x + w <= width
        and y + h <= height
    ):
        return False
    hints = run("xprop", "-id", wid, "WM_NORMAL_HINTS", "_NET_WM_WINDOW_TYPE")
    requested = re.search(r"specified location: (-?\d+), (-?\d+)", hints)
    if requested:
        x, y = map(int, requested.groups())
    elif x == 0 and y == 0:
        pos = re.search(r"x:(\d+) y:(\d+)", run("xdotool", "getmouselocation"))
        if pos:
            x, y = map(int, pos.groups())
            y += 16
    x = max(0, min(x, width - w))
    y = max(41, min(y, height - h))
    if x < 61 and y < 99:
        if width - w >= 61:
            x = 61
        elif height - h >= 99:
            y = 99
    move(wid, x, y, -1, -1)
    return True


def watch():
    global main, cards, last, detached, ready, pendingSize, retryAt
    windows = {}
    screen = run("xdotool", "getdisplaygeometry").split()
    if len(screen) != 2:
        return
    sw, sh = map(int, screen)
    for row in run("wmctrl", "-lxG").splitlines():
        fields = row.split(None, 8)
        if len(fields) < 8:
            continue
        wid, desk, x, y, w, h, cls, host, *title = fields
        title = title[0] if title else ""
        if cls.startswith("selkies-desktop."):
            if title in ("selkies-desktop panel", "selkies-desktop wallpaper"):
                run("xdotool", "windowunmap", wid)
                run("xsetroot", "-solid", "#ededed")
            continue
        windows[wid] = (int(x), int(y), int(w), int(h), cls, title)
    login = None
    if main not in windows or windows[main][2:4] == (280, 380):
        main = None
    for wid, (x, y, w, h, cls, title) in windows.items():
        if cls != "wechat.wechat" or title != "微信":
            continue
        if (w, h) == (280, 380):
            login = wid
            if (x, y) != ((sw - w) // 2, (sh - h) // 2):
                move(wid, (sw - w) // 2, (sh - h) // 2, w, h)
        elif (
            not main
            and w >= 420
            and h >= 408
            and "window id" not in run("xprop", "-id", wid, "WM_TRANSIENT_FOR")
        ):
            main = wid
    mode = (
        "main"
        if main
        else "login"
        if login and len(windows) == 1
        else "dialog"
        if windows
        else "waiting"
    )
    if main or login:
        state = run("xprop", "-id", main or login, "_NET_WM_STATE")
        if "HIDDEN" in state:
            run("wmctrl", "-ia", main or login)
    layout = []
    edge = width
    heightNeeded = height
    if main:
        for wid, (x, y, w, h, cls, title) in windows.items():
            extension = cls.lower().startswith("com.tencent.wechatappex.")
            if wid != main and cls == "wechat.wechat" and title == "设置":
                settings_state = run("xprop", "-id", wid, "_NET_WM_STATE")
                if "MAXIMIZED" in settings_state:
                    run(
                        "wmctrl",
                        "-ir",
                        wid,
                        "-b",
                        "remove,maximized_vert,maximized_horz",
                    )
                    continue
            if (
                wid == main
                or not detached
                or (cls != "wechat.wechat" and not extension)
            ):
                continue
            if w < 240 or h < 200 or edge + w > 3800 or h > 2000:
                continue
            props = run(
                "xprop",
                "-id",
                wid,
                "WM_TRANSIENT_FOR",
                "_NET_WM_WINDOW_TYPE",
                "_NET_WM_STATE",
            )
            if "_TYPE_UTILITY" in props:
                continue
            if not any(t in props for t in ["_TYPE_NORMAL", "_TYPE_DIALOG"]) or any(
                t in props
                for t in ["FULLSCREEN", "MAXIMIZED", "_TYPE_MENU", "_TYPE_TOOLTIP"]
            ):
                continue
            if "HIDDEN" in props:
                continue
            layout.append(
                (
                    wid,
                    edge,
                    w,
                    h,
                    3
                    if title == "设置"
                    else 1
                    if title == "朋友圈"
                    else 2
                    if extension or "_TYPE_DIALOG" in props
                    else 0,
                )
            )
            heightNeeded = max(heightNeeded, h)
            edge += w
        # WebKit may defer resize events when the main window loses focus.
        wanted = (edge, heightNeeded)
        if (sw, sh) == wanted:
            pendingSize = None
        elif pendingSize != wanted:
            pendingSize = wanted
            retryAt = time.monotonic() + 1.2
        elif time.monotonic() >= retryAt:
            retryAt = time.monotonic() + 3
            modeName = f"selkies-{edge}x{heightNeeded}"
            if modeName in run("xrandr", "--query").split():
                run("xrandr", "--output", "screen", "--mode", modeName)
            elif layout:
                detached = False
                return
        if layout and sw >= width and sh >= height:
            if "MAXIMIZED" in state:
                run("wmctrl", "-ir", main, "-b", "remove,maximized_vert,maximized_horz")
            if windows[main][:4] != (0, 0, width, height):
                move(main, 0, 0, width, height)
            for wid, left, w, h, _ in layout:
                if left + w <= sw and h <= sh and windows[wid][:2] != (left, 0):
                    move(wid, left, 0, w, h)
        elif not layout and ("MAXIMIZED" not in state or windows[main][:2] != (0, 0)):
            run("wmctrl", "-ir", main, "-b", "add,maximized_vert,maximized_horz")
        separated = {item[0] for item in layout}
        for wid, (x, y, w, h, cls, title) in windows.items():
            if wid == main or wid in separated:
                continue
            if (
                cls == "wechat.wechat"
                and w <= width
                and h <= height - 41
                and place_popup(wid, x, y, w, h)
            ):
                continue
            if (
                wid in cards
                or x >= width
                or y >= height
                or (x + w > width and w <= width)
                or (y + h > height and h <= height)
            ):
                move(wid, max(0, (width - w) // 2), max(0, (height - h) // 2), -1, -1)
    ready = {
        wid
        for wid, left, w, h, _ in layout
        if windows[wid][:4] == (left, 0, w, h) and left + w <= sw and h <= sh
    }
    cards = {item[0]: item for item in layout}
    msg = " ".join([mode] + [",".join(map(str, item)) for item in layout])
    if msg != last:
        print(msg, flush=True)
        last = msg


pendingSize = None
retryAt = 0
main = last = None
cards = {}
ready = set()
held = None
detached = True
width, height = map(int, sys.argv[1:3])
nextCheck = 0
buffer = b""
while True:
    if time.monotonic() >= nextCheck:
        watch()
        nextCheck = time.monotonic() + 0.45
    if b"\n" not in buffer:
        readable = select.select(
            [sys.stdin, xfd], [], [], max(0, nextCheck - time.monotonic())
        )[0]
        while x11.XPending(display):
            x11.XNextEvent(display, event)
            if c_int.from_buffer(event).value in (18, 19):  # UnmapNotify, MapNotify
                nextCheck = min(nextCheck, time.monotonic() + 0.015)
        if sys.stdin not in readable:
            continue
        chunk = os.read(0, 8192)
        if not chunk:
            break
        buffer += chunk
        continue
    raw, buffer = buffer.split(b"\n", 1)
    line = raw.decode("ascii")
    parts = line.split()
    if len(parts) < 2:
        continue
    op, wid, *args = parts
    if op == "up" and held is not None:
        button(held, False)
        held = None
        continue
    if op == "export" and main:
        run("xdotool", "key", "Escape", "mouseup", "1")
    elif op == "avatar" and main and held is None:
        # Target the original icon only when the main window is in place.
        if any(
            row.split()[:4] == [main, "0", "0", "0"]
            for row in run("wmctrl", "-lG").splitlines()
        ):
            run("wmctrl", "-ia", main)
            xt.XTestFakeMotionEvent(display, -1, 31, 63, 0)
            button(1, True)
            button(1, False)
    elif op == "size":
        ready.clear()
        width, height = int(wid), int(args[0])
        nextCheck = 0
    elif op == "detach":
        detached = wid == "1"
        nextCheck = 0
    elif wid in cards:
        if op == "close":
            run("wmctrl", "-ic", wid)
        elif op == "focus":
            run("wmctrl", "-ia", wid)
        elif wid in ready and op in ("down", "scroll", "drag"):
            _, left, w, h, _ = cards[wid]
            x, y, b = map(int, args)
            xt.XTestFakeMotionEvent(
                display, -1, left + min(w - 1, max(0, x)), min(h - 1, max(0, y)), 0
            )
            if op == "down" and held is None and b in (1, 3):
                held = b
                button(b, True)
            elif op == "scroll" and b in (4, 5):
                button(b, True)
                button(b, False)
            else:
                x11.XFlush(display)
if held is not None:
    button(held, False)
# Leave the container usable when the desktop client disconnects.
if main and cards:
    for wid in cards:
        move(wid, 40, 40, -1, -1)
    run("wmctrl", "-ir", main, "-b", "add,maximized_vert,maximized_horz")
