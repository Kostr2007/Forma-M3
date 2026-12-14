#!/usr/bin/env python3
"""Exercise Forma against real X11 and i3 using a private X server and synthetic windows."""

from argparse import ArgumentParser
from contextlib import contextmanager, suppress
import ctypes
import importlib.util
import json
import os
from pathlib import Path
import secrets
import shlex
import shutil
import signal
import statistics
import subprocess
import sys
import tempfile
import threading
import time
import zlib


HERE = Path(__file__).resolve().parent
HELPER = importlib.util.spec_from_file_location("launcher_live_motion", HERE / "launcher-live-motion.py")
support = importlib.util.module_from_spec(HELPER)
sys.dont_write_bytecode = True
HELPER.loader.exec_module(support)

STUDIO = "1: Studio"
FOCUS = "2: Focus"
EDITOR = "Редактор · тест Forma"
FILES = "Файлы · тест Forma"
TERMINAL = "Терминал · тест Forma"
PANEL = "^Forma 3 · Стык$"
SAMPLE_HZ = 75
WAIT = 0.78


class CursorImage(ctypes.Structure):
    _fields_ = [
        ("x", ctypes.c_short), ("y", ctypes.c_short),
        ("width", ctypes.c_ushort), ("height", ctypes.c_ushort),
        ("xhot", ctypes.c_ushort), ("yhot", ctypes.c_ushort),
        ("serial", ctypes.c_ulong), ("pixels", ctypes.POINTER(ctypes.c_ulong)),
    ]


class XRectangle(ctypes.Structure):
    _fields_ = [
        ("x", ctypes.c_short), ("y", ctypes.c_short),
        ("width", ctypes.c_ushort), ("height", ctypes.c_ushort),
    ]


class Display(support.Frames):
    def __init__(self, display):
        super().__init__(display)
        self.fixes = support.library("Xfixes", "*-libxfixes-*/lib/libXfixes.so.3")
        self.extent = support.library("Xext", "*-libxext-*/lib/libXext.so.6")
        types = {
            "XStringToKeysym": (self.x, ctypes.c_ulong, [ctypes.c_char_p]),
            "XInternAtom": (self.x, ctypes.c_ulong, [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_int]),
            "XFixesGetCursorImage": (self.fixes, ctypes.POINTER(CursorImage), [ctypes.c_void_p]),
            "XFree": (self.x, ctypes.c_int, [ctypes.c_void_p]),
            "XShapeGetRectangles": (self.extent, ctypes.POINTER(XRectangle),
                                    [ctypes.c_void_p, ctypes.c_ulong, ctypes.c_int,
                                     ctypes.POINTER(ctypes.c_int), ctypes.POINTER(ctypes.c_int)]),
            "XGetSelectionOwner": (self.x, ctypes.c_ulong, [ctypes.c_void_p, ctypes.c_ulong]),
            "XTestFakeMotionEvent": (self.xt, ctypes.c_int,
                                     [ctypes.c_void_p, ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_ulong]),
            "XTestFakeButtonEvent": (self.xt, ctypes.c_int,
                                     [ctypes.c_void_p, ctypes.c_uint, ctypes.c_int, ctypes.c_ulong]),
        }
        for name, (library, return_type, arguments) in types.items():
            function = getattr(library, name)
            function.restype, function.argtypes = return_type, arguments

    def send_keys(self, *names):
        codes = [self.x.XKeysymToKeycode(self.d, self.x.XStringToKeysym(name.encode())) for name in names]
        assert all(codes), names
        start = time.monotonic()
        for code in codes:
            self.xt.XTestFakeKeyEvent(self.d, code, 1, 0)
        for code in reversed(codes):
            self.xt.XTestFakeKeyEvent(self.d, code, 0, 0)
        self.x.XSync(self.d, 0)
        return start

    def move(self, point):
        self.xt.XTestFakeMotionEvent(self.d, 0, *point, 0)
        self.x.XSync(self.d, 0)

    def click(self, point):
        self.move(point)
        start = time.monotonic()
        self.xt.XTestFakeButtonEvent(self.d, 1, 1, 0)
        self.xt.XTestFakeButtonEvent(self.d, 1, 0, 0)
        self.x.XSync(self.d, 0)
        return start

    def compositor(self):
        atom = self.x.XInternAtom(self.d, b"_NET_WM_CM_S0", False)
        return bool(self.x.XGetSelectionOwner(self.d, atom))


    def receives(self, xid, point):
        left, top, _, _ = self.geometry(xid)
        x, y = point[0] - left, point[1] - top
        count, ordering = ctypes.c_int(), ctypes.c_int()
        rectangles = self.extent.XShapeGetRectangles(self.d, xid, 2, ctypes.byref(count), ctypes.byref(ordering))
        if not rectangles:
            return False
        try:
            return any(rect.x <= x < rect.x + rect.width and rect.y <= y < rect.y + rect.height
                       for rect in rectangles[:count.value])
        finally:
            self.x.XFree(rectangles)

    def video_frame(self, canvas):
        frame = bytearray(self.capture(canvas))
        cursor = self.fixes.XFixesGetCursorImage(self.d)
        if not cursor:
            return frame
        try:
            image = cursor.contents
            x, y = image.x - image.xhot, image.y - image.yhot
            _, _, width, height = canvas
            for row in range(image.height):
                if not 0 <= y + row < height:
                    continue
                for column in range(image.width):
                    if not 0 <= x + column < width:
                        continue
                    pixel = image.pixels[row * image.width + column]
                    alpha = pixel >> 24 & 255
                    if not alpha:
                        continue
                    index = ((y + row) * width + x + column) * 4
                    for part in range(3):
                        color = pixel >> (part * 8) & 255
                        frame[index + part] = min(255, color + (frame[index + part] * (255 - alpha) + 127) // 255)
        finally:
            self.x.XFree(cursor)
        return frame


def wait_for(predicate, description, timeout=5):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if result := predicate():
            return result
        time.sleep(0.012)
    raise RuntimeError(description)


def terminate(process):
    if process.poll() is None:
        with suppress(ProcessLookupError):
            os.killpg(process.pid, signal.SIGTERM)
    try:
        process.wait(timeout=2)
    except subprocess.TimeoutExpired:
        with suppress(ProcessLookupError):
            os.killpg(process.pid, signal.SIGKILL)
        process.wait(timeout=2)


class Fixture:
    def __init__(self, root, output, options):
        self.root, self.output, self.options = root, output, options
        self.processes = []
        self.env = {key: value for key, value in os.environ.items()
                    if not key.startswith(("QT_", "QML_", "FORMA_", "XDG_", "LD_", "__GL", "__NV"))
                    and key not in {"DISPLAY", "I3SOCK", "WAYLAND_DISPLAY", "SESSION_MANAGER", "XENVIRONMENT"}}
        for variable, name in (
            ("HOME", "home"), ("XDG_RUNTIME_DIR", "run"), ("XDG_CACHE_HOME", "cache"),
            ("XDG_CONFIG_HOME", "config"), ("XDG_DATA_HOME", "data"),
            ("XDG_STATE_HOME", "state"), ("XDG_CONFIG_DIRS", "system-config"), ("XDG_DATA_DIRS", "system-data"),
        ):
            path = root / name
            path.mkdir(mode=0o700)
            self.env[variable] = str(path)
        # Each run gets a private Xauthority and local-only display. Never reuse the desktop display.
        live_display = os.environ.get("DISPLAY", "").partition(".")[0]
        number = next(i for i in secrets.SystemRandom().sample(range(400, 900), 500)
                      if f":{i}" != live_display and not Path(f"/tmp/.X{i}-lock").exists()
                      and not Path(f"/tmp/.X11-unix/X{i}").exists())
        auth = root / "auth"
        auth.touch(mode=0o600)
        self.env.update(DISPLAY=f":{number}", XAUTHORITY=str(auth), LC_ALL="C.UTF-8",
                        XDG_CURRENT_DESKTOP="i3", QT_QPA_PLATFORM="xcb",
                        QT_SCALE_FACTOR=str(options.qt_scale), QT_SCALE_FACTOR_ROUNDING_POLICY="PassThrough",
                        DBUS_SESSION_BUS_ADDRESS=f"unix:path={root / 'no-session-bus'}",
                        __GLX_VENDOR_LIBRARY_NAME="mesa", LIBGL_ALWAYS_SOFTWARE="1")
        if options.software:
            self.env["QT_QUICK_BACKEND"] = "software"
        self.canvas = (0, 0, options.width, options.height)
        self.capture = None

    def run(self, *args, check=True, **kwargs):
        return subprocess.run(args, env=self.env, check=check, text=True, capture_output=True, timeout=10, **kwargs)

    def spawn(self, log, *args):
        with (self.output / log).open("a") as output:
            process = subprocess.Popen(args, env=self.env, stdin=subprocess.DEVNULL,
                                       start_new_session=True, stdout=output, stderr=output)
        self.processes.append(process)
        return process

    def start(self):
        self.run("xauth", "-f", self.env["XAUTHORITY"], "add", self.env["DISPLAY"],
                 "MIT-MAGIC-COOKIE-1", secrets.token_hex(16))
        self.spawn("xvfb.log", "Xvfb", self.env["DISPLAY"], "-screen", "0",
                   f"{self.options.width}x{self.options.height}x24", "-dpi", str(self.options.server_dpi),
                   "-auth", self.env["XAUTHORITY"], "-nolisten", "tcp", "-noreset")
        wait_for(lambda: self.run("xset", "q", check=False).returncode == 0, "private Xvfb unavailable")
        self.run("xrdb", "-merge", input=f"Xft.dpi: {self.options.xft_dpi}\n")
        assert f"Xft.dpi:\t{self.options.xft_dpi}" in self.run("xrdb", "-query").stdout
        self.run("xsetroot", "-solid", "#253b36")
        self.capture = self.open_display()

        # Only the test display receives F8. Applications have ordinary i3 and Qt focus rules.
        manager = self.root / "i3.conf"
        private_socket = self.root / "run" / "ipc.sock"
        self.env["I3SOCK"] = str(private_socket)
        app_log = shlex.quote(str(self.output / "app.log"))
        shortcut = shlex.join(self.app_command)
        direct = shlex.join(self.direct_command)
        manager.write_text(
            'font pango:monospace 9\n'
            f'ipc-socket "{private_socket}"\n'
            'default_border pixel 1\n'
            'default_floating_border pixel 0\n'
            'focus_follows_mouse no\n'
            f'bindsym F8 exec --no-startup-id {shortcut} >> {app_log} 2>&1\n'
            f'bindsym F9 exec --no-startup-id {direct} >> {app_log} 2>&1\n',
            encoding="utf-8",
        )
        self.spawn("i3.log", "i3", "-c", str(manager))
        wait_for(lambda: self.run("i3-msg", "-t", "get_version", check=False).returncode == 0,
                 "private i3 IPC unavailable")
        self.env["I3SOCK"] = self.run("i3", "--get-socketpath").stdout.strip()
        assert self.env["I3SOCK"].startswith(self.env["XDG_RUNTIME_DIR"] + "/")
        if self.options.picom:
            self.spawn("picom.log", "picom", "--config", str(self.options.picom), *self.options.picom_arg)
            wait_for(self.capture.compositor, "Picom did not acquire the private X11 compositor selection")

        self.ids = {}
        self.command(f'workspace "{STUDIO}"; split h')
        self.term("files", FILES, "#dce8df", "#21372d", "FORMA  |  Files\n\nProject materials\n\n  layouts/\n  screenshots/\n  workspace.md")
        self.term("editor", EDITOR, "#e8ecda", "#253523", "FORMA  |  Editor\n\nWorkspace notes\n\n  Exact-window return\n  Synthetic X11 test")
        self.command(f'workspace "{FOCUS}"')
        self.term("terminal", TERMINAL, "#21352f", "#e7f2ce", "FORMA  |  Terminal\n\n$ workspace status\n  Focus workspace\n  Synthetic X11 test")
        self.focus("editor")
        self.capture.move((8, 8))
        time.sleep(WAIT)

    def open_display(self):
        saved = os.environ.get("XAUTHORITY")
        os.environ["XAUTHORITY"] = self.env["XAUTHORITY"]
        try:
            return Display(self.env["DISPLAY"])
        finally:
            if saved is not None:
                os.environ["XAUTHORITY"] = saved
            else:
                os.environ.pop("XAUTHORITY", None)

    @property
    def direct_command(self):
        return [str(self.options.app), *self.options.app_arg,
                *(["--reduced-motion"] if self.options.reduced else [])]

    @property
    def app_command(self):
        return self.direct_command + (["--anchor"] if self.options.mode == "candidate" else [])

    def term(self, name, title, background, foreground, content):
        self.spawn("windows.log", "xterm", "-u8", "-xrm", "XTerm*utf8Title: true",
                   "-title", title, "-name", "forma-fixture-" + name,
                   "-bg", background, "-fg", foreground, "-fa", "monospace", "-fs", "13", "-b", "19",
                   "-e", "sh", "-c", 'printf "%s\\n" "$1"; sleep 180', "sh", content)
        self.ids[name] = wait_for(lambda: self.search("--classname", f"^forma-fixture-{name}$"),
                                  f"synthetic {name} did not map")
        window_id = hex(self.ids[name])
        self.run("xprop", "-id", window_id, "-f", "_NET_WM_NAME", "8u", "-set", "_NET_WM_NAME", title)
        assert title in self.run("xprop", "-id", window_id, "_NET_WM_NAME").stdout
        wait_for(lambda: self.active_window() == self.ids[name], f"synthetic {name} did not get focus")

    def search(self, criteria, pattern):
        result = self.run("xdotool", "search", "--onlyvisible", criteria, pattern, check=False)
        return int(result.stdout.splitlines()[0]) if result.returncode == 0 and result.stdout.strip() else None

    def active_window(self):
        active = self.run("xdotool", "getactivewindow", check=False)
        return int(active.stdout.strip()) if active.returncode == 0 and active.stdout.strip() else None

    def input_focus(self):
        focused = self.run("xdotool", "getwindowfocus", check=False)
        return int(focused.stdout.strip()) if focused.returncode == 0 and focused.stdout.strip() else None

    def panel(self):
        return self.search("--name", self.options.panel_title)

    def panel_geometry(self):
        xid = wait_for(self.panel, "Forma panel did not map")
        return self.capture.geometry(xid)

    def keyboard_shortcut(self):
        return self.capture.send_keys("F9")

    def workspace(self):
        rows = json.loads(self.run("i3-msg", "-t", "get_workspaces").stdout)
        return next((row["name"] for row in rows if row["focused"]), None)

    def command(self, command):
        result = json.loads(self.run("i3-msg", "-t", "command", command).stdout)
        assert all(response.get("success") for response in result), result

    def focus(self, name):
        self.command(f'[id="{self.ids[name]}"] focus')
        wait_for(lambda: self.active_window() == self.ids[name], f"did not focus exact XID of {name}")

    def check_arrival(self, name, workspace):
        wait_for(lambda: self.workspace() == workspace and self.active_window() == self.ids[name],
                 f"expected workspace {workspace!r} and XID {self.ids[name]}, got "
                 f"{self.workspace()!r} and XID {self.active_window()}")

    def trail(self):
        files = list(Path(self.env["XDG_RUNTIME_DIR"]).glob("forma-i3-trail-*.json"))
        return json.loads(files[0].read_text()) if files else None

    def close(self):
        if self.capture:
            self.capture.close()
        for process in reversed(self.processes):
            terminate(process)


@contextmanager
def fixture(options, output):
    with tempfile.TemporaryDirectory(prefix="forma-workspace-x11-") as dirname:
        instance = Fixture(Path(dirname), output, options)
        try:
            instance.start()
            yield instance
        finally:
            instance.close()


def point_in_panel(instance, logical_x, logical_y):
    x, y, width, _ = instance.panel_geometry()
    factor = width / (660 if instance.options.mode == "baseline" else 720)
    return (round(x + logical_x * factor), round(y + logical_y * factor))


def frame_hash(pixels):
    return zlib.crc32(pixels)


def crop(data, stride, box):
    left, top, width, height = box
    offset = left * 4
    return b"".join(data[y * stride + offset:y * stride + offset + width * 4]
                    for y in range(top, top + height))


def marker_position(pixels, canvas_width, bounds):
    x, y, width, height = bounds
    stride = canvas_width * 4
    longest = 0
    center = None
    for row in range(y, y + height):
        count = 0
        for column in range(x, x + width):
            offset = row * stride + column * 4
            blue, green, red = pixels[offset:offset + 3]
            if abs(blue - 78) <= 4 and abs(green - 97) <= 4 and abs(red - 52) <= 4:
                count += 1
                if count > longest:
                    longest = count
                    center = column - (count - 1) / 2
            else:
                count = 0
    return round(center, 1) if longest >= 24 else None


def sample(instance, name, act, duration=1.04, retain=False, roi=None, marker=None):
    capture = instance.capture
    box = instance.canvas
    before = capture.capture(box if retain or roi is None else roi)
    stride = box[2] * 4
    def region(pixels):
        return crop(pixels, stride, roi) if retain and roi else pixels
    baseline = region(before)
    base_hash = frame_hash(baseline)
    visible_offsets = [4 * (y * roi[2] + x) for y in range(3, roi[3], 8)
                       for x in range(3, roi[2], 8)] if roi else []

    def visible_change(pixels):
        changed = 0
        for offset in visible_offsets:
            if any(abs(a - b) >= 6 for a, b in zip(pixels[offset:offset + 3], baseline[offset:offset + 3])):
                changed += 1
                if changed == 6:
                    return True
        return False
    stored = {base_hash: before} if retain else {}
    epoch = act()
    samples = []
    exposed = []
    trace = []
    if marker:
        trace.append((0.0, marker_position(before, box[2], marker)))
    step = 1 / SAMPLE_HZ
    target = epoch
    while target < epoch + duration:
        delay = target - time.monotonic()
        if delay > 0:
            time.sleep(delay)
        pixels = capture.capture(box if retain or roi is None else roi)
        observed = time.monotonic() - epoch
        observed_pixels = region(pixels)
        digest = frame_hash(observed_pixels)
        samples.append((observed, digest))
        if digest != base_hash and (not roi or visible_change(observed_pixels)):
            exposed.append((observed, digest))
        if marker:
            position = marker_position(pixels, box[2], marker)
            if position != trace[-1][1]:
                trace.append((round(observed * 1000, 1), position))
        if retain:
            stored.setdefault(digest, pixels)
        target = max(target + step, epoch + int(observed / step) * step)
    changed = [(seconds, digest) for seconds, digest in samples if digest != base_hash]
    assert exposed, f"{name}: no actual visible pixel change"
    first, first_hash = exposed[0]
    final = samples[-1][1]
    landing = next((seconds for seconds, digest in reversed(samples) if digest != final), None)
    if landing is not None:
        landing = next((seconds for seconds, digest in samples if seconds > landing and digest == final), None)
    elif first_hash == final:
        landing = first
    stable = landing is not None and samples[-1][0] - landing >= 0.08
    if retain:
        middle_time = first + min(0.072, ((landing or first + 0.2) - first) / 2)
        middle = min(exposed, key=lambda row: abs(row[0] - middle_time))[1]
        phases = {"before": base_hash, "first": first_hash, "middle": middle, "landed": final}
        for phase, digest in phases.items():
            support.png(instance.output / f"{name}-{phase}.png", stored[digest], box[2], box[3])
    result = {"first_pixel_ms": round(first * 1000, 1),
              "landing_ms": round(landing * 1000, 1) if stable else None,
              "capture_fps": round(len(samples) / samples[-1][0], 1),
              "frames": len(samples),
              "changed_states": len(set(digest for _, digest in changed)), "observed_region": roi or box}
    if marker:
        result["marker_center_x_by_frame_ms"] = trace
    return result


class Movie:
    def __init__(self, instance):
        self.instance = instance
        self.binary = str(instance.options.ffmpeg)
        self.path = instance.output / "route-normal.mp4"
        self.stop = threading.Event()
        self.error = None
        self.frames = 0

    def start(self):
        capture = self.instance.open_display()
        fps = 50
        width, height = self.instance.options.width, self.instance.options.height
        with (self.instance.output / "ffmpeg.log").open("a") as log:
            self.process = subprocess.Popen(
                [self.binary, "-hide_banner", "-loglevel", "error", "-f", "rawvideo", "-framerate", str(fps),
                 "-pixel_format", "bgr0", "-video_size", f"{width}x{height}", "-i", "-", "-c:v", "libx264",
                 "-threads", "2", "-crf", "16", "-pix_fmt", "yuv420p", "-preset", "ultrafast",
                 "-movflags", "+faststart", "-y", str(self.path)],
                stdin=subprocess.PIPE, start_new_session=True, stdout=log, stderr=log,
            )
        self.instance.processes.append(self.process)

        def record():
            try:
                started = time.monotonic()
                next_frame = started
                while not self.stop.is_set():
                    self.stop.wait(max(0, next_frame - time.monotonic()))
                    frame = capture.video_frame(self.instance.canvas)
                    next_frame += 1 / fps
                    # Keep time if encoding is momentarily late. Reuse this actual frame when filling missed slots.
                    due = max(1, round((time.monotonic() - started) * fps) + 1 - self.frames)
                    for _ in range(due):
                        self.process.stdin.write(frame)
                        self.frames += 1
            except (OSError, RuntimeError) as error:
                self.error = error
            finally:
                capture.close()
                with suppress(BrokenPipeError):
                    self.process.stdin.close()

        self.worker = threading.Thread(target=record, daemon=True)
        self.worker.start()
        time.sleep(0.35)
        assert not self.error and self.process.poll() is None, "video capture failed (see ffmpeg.log)"

    def finish(self):
        self.stop.set()
        self.worker.join(timeout=8)
        assert not self.worker.is_alive()
        assert self.process.wait(timeout=8) == 0 and not self.error, self.error
        assert self.path.stat().st_size > 10000
        subprocess.run([self.binary, "-hide_banner", "-loglevel", "error", "-y", "-i", str(self.path),
                        "-vf", "setpts=2.5*PTS", "-an", "-c:v", "libx264", "-pix_fmt", "yuv420p",
                        "-threads", "2", "-crf", "16", "-preset", "ultrafast", "-movflags", "+faststart",
                        str(self.instance.output / "route-slow.mp4")],
                       check=True, timeout=30)


@contextmanager
def record_movie(instance):
    movie = Movie(instance) if instance.options.ffmpeg else None
    if movie:
        movie.start()
    try:
        yield
    finally:
        if movie:
            movie.finish()


def open_shortcut(instance):
    return instance.capture.send_keys("F8")


def close_shortcut(instance):
    return instance.capture.send_keys("Escape")


def wait_closed(instance):
    wait_for(lambda: not instance.panel(), "Forma panel did not close")


def run_baseline(instance):
    key, click = instance.capture.send_keys, instance.capture.click
    phases = {}
    width, height = instance.canvas[2:]
    open_roi = (width // 2 - 200, height // 2 - 180, 400, 360)
    with record_movie(instance):
        phases["open"] = sample(instance, "01-open", lambda: open_shortcut(instance), retain=True, roi=open_roi)
        physical = instance.panel_geometry()
        moved = point_in_panel(instance, 330, 208)
        phases["switch"] = sample(instance, "02-switch", lambda: click(moved), retain=True)
        instance.check_arrival("terminal", FOCUS)
        wait_closed(instance)
        assert instance.trail()["window"] == str(instance.ids["editor"])
        phases["reopen"] = sample(instance, "03-reopen-trace", lambda: open_shortcut(instance), retain=True, roi=open_roi)
        return_point = point_in_panel(instance, 215, 177)
        phases["return"] = sample(instance, "04-return", lambda: click(return_point), retain=True)
        instance.check_arrival("editor", STUDIO)
        wait_closed(instance)
        open_shortcut(instance)
        instance.panel_geometry()
        time.sleep(WAIT)
        phases["close"] = sample(instance, "05-close", lambda: close_shortcut(instance), retain=True)
        wait_closed(instance)
        instance.check_arrival("editor", STUDIO)

    # Enter the switcher with no prior trace so QML focuses the active desktop.
    for path in Path(instance.env["XDG_RUNTIME_DIR"]).glob("forma-i3-trail-*.json"):
        path.unlink()
    open_shortcut(instance)
    instance.panel_geometry()
    time.sleep(WAIT)
    key("Right")
    key("Return")
    instance.check_arrival("terminal", FOCUS)
    open_shortcut(instance)
    instance.panel_geometry()
    time.sleep(WAIT)
    key("Return")
    instance.check_arrival("editor", STUDIO)

    retry = []
    for _ in range(instance.options.repeat):
        time.sleep(0.16)
        retry.append(sample(instance, "opening sample", lambda: open_shortcut(instance), roi=open_roi))
        instance.panel_geometry()
        close_shortcut(instance)
        wait_closed(instance)
        time.sleep(0.24)
    return {"phases": phases, "repeat_open": retry, "panel_geometry": physical,
            "checks": ["mouse: switch and exact XID return", "keyboard: switch and exact XID return", "Esc closes"]}


def save_frame(instance, name):
    frame = instance.capture.capture(instance.canvas)
    support.png(instance.output / (name + ".png"), frame, *instance.canvas[2:])


def run_candidate(instance):
    key, click = instance.capture.send_keys, instance.capture.click
    phases = {}
    open_shortcut(instance)
    physical = instance.panel_geometry()
    panel_xid = instance.panel()
    source = point_in_panel(instance, 86, 33)
    desk_a = point_in_panel(instance, 125, 218)
    desk_b = point_in_panel(instance, 350, 218)
    trace = point_in_panel(instance, 208, 311)

    x, y, width, height = physical
    factor = width / 720
    open_roi = (x, y + round(55 * factor), width, max(1, height - round(55 * factor)))
    marker_roi = (x + round(44 * factor), y + round(269 * factor), round(442 * factor), round(7 * factor))
    # Ignore top-level map/focus transitions when recording expansion from the ready source chip.
    time.sleep(WAIT)
    assert instance.input_focus() != panel_xid and instance.active_window() == instance.ids["editor"]

    with record_movie(instance):
        instance.capture.move(source)
        phases["open"] = sample(instance, "01-open", lambda: click(source), retain=True, roi=open_roi)
        wait_for(lambda: instance.input_focus() == panel_xid, "clicked chip did not focus the panel")
        phases["switch"] = sample(instance, "02-switch", lambda: click(desk_b), retain=True, marker=marker_roi)
        wait_for(lambda: instance.workspace() == FOCUS, "desk B click did not switch i3")
        wait_for(lambda: instance.trail() and instance.trail()["window"] == str(instance.ids["editor"]),
                 "desk B click did not remember the exact editor XID")
        save_frame(instance, "03-live-trace")
        phases["return"] = sample(instance, "04-return", lambda: click(trace), retain=True)
        instance.check_arrival("editor", STUDIO)
        wait_for(lambda: instance.input_focus() == instance.ids["editor"], "return did not move X input to Editor")
        click(source)
        time.sleep(0.39)
        phases["close"] = sample(instance, "05-close", lambda: close_shortcut(instance), retain=True, roi=open_roi)
        instance.check_arrival("editor", STUDIO)
        wait_for(lambda: instance.input_focus() == instance.ids["editor"], "Esc did not return real X focus")

    # Repeat from an already mapped chip, separately from video recording.
    retry = []
    for _ in range(instance.options.repeat):
        time.sleep(0.16)
        retry.append(sample(instance, "opening sample", lambda: click(source), roi=open_roi))
        close_shortcut(instance)
        wait_for(lambda: instance.input_focus() == instance.ids["editor"], "repeated Esc did not restore X focus")
        time.sleep(0.36)

    # Time the cold command from the same Studio fixture used for the installed pilot.
    direct_timings = []
    if instance.options.repeat:
        instance.run(*instance.direct_command, "--quit")
        wait_closed(instance)
        for _ in range(instance.options.repeat):
            time.sleep(0.16)
            direct_timings.append(sample(instance, "keyboard opening sample", instance.keyboard_shortcut, roi=open_roi))
            wait_for(instance.panel, "direct timing run did not map")
            close_shortcut(instance)
            wait_closed(instance)
            time.sleep(0.3)
        open_shortcut(instance)
        panel_xid = wait_for(instance.panel, "anchor did not remap after keyboard timing")
        wait_for(lambda: instance.capture.receives(panel_xid, source), "remapped anchor did not accept pointer input")

    progress_data = {"phases": phases, "repeat_open": retry, "repeat_direct_open": direct_timings,
                     "panel_geometry": physical}
    measure_summary(progress_data)
    (instance.output / "qa-recording.json").write_text(json.dumps(progress_data, ensure_ascii=False, indent=2) + "\n")

    # Reopen while the preceding close still has geometry in flight.
    click(source)
    time.sleep(0.044)
    wait_for(lambda: instance.input_focus() == panel_xid, "opening did not acquire X input")
    start = close_shortcut(instance)
    wait_for(lambda: instance.input_focus() == instance.ids["editor"], "Esc did not immediately release X input",
             timeout=0.3)
    release_ms = round((time.monotonic() - start) * 1000, 1)
    click(source)
    wait_for(lambda: instance.input_focus() == panel_xid, "click during retreat did not reopen")
    wait_for(lambda: instance.capture.receives(panel_xid, desk_b), "reopened panel did not restore its input region")

    # Confirm each real i3 workspace transition while retargeting before the preceding 230ms marker settles.
    rapid = []
    for leg, (point, workspace) in enumerate(((desk_b, FOCUS), (desk_a, STUDIO), (desk_b, FOCUS)), start=1):
        previous = instance.workspace()
        assert previous != workspace, (leg, previous, workspace)
        started = click(point)
        try:
            wait_for(lambda: instance.workspace() == workspace,
                     f"rapid leg {leg}: {previous} → {workspace} did not commit", timeout=1)
        except RuntimeError as error:
            save_frame(instance, f"rapid-leg-{leg}-failure")
            raise RuntimeError(f"{error}. X focus {instance.input_focus()}, overlay {panel_xid}, "
                               f"shape receives {instance.capture.receives(panel_xid, point)}") from error
        rapid.append(time.monotonic() - started)
        time.sleep(max(0, 0.055 - rapid[-1]))
    time.sleep(0.30)
    assert instance.workspace() == FOCUS
    close_shortcut(instance)
    wait_for(lambda: instance.input_focus() == instance.ids["terminal"], "close on B did not restore Terminal")

    # A click under the transparent input region should still reach the underlying desktop.
    instance.focus("editor")
    time.sleep(0.5)
    click(point_in_panel(instance, 150, 475))
    wait_for(lambda: instance.input_focus() == instance.ids["files"], "closed overlay intercepted underlying window")
    instance.focus("editor")

    # Kill the exact remembered fixture window while the panel stays open on B.
    click(source)
    time.sleep(0.35)
    click(desk_b)
    wait_for(lambda: instance.workspace() == FOCUS, "failed to get B before destroying remembered window")
    wait_for(lambda: instance.trail() and instance.trail()["window"] == str(instance.ids["editor"]),
             "destroy fixture: remembered window was not the Editor")
    instance.command(f'[id="{instance.ids["editor"]}"] kill')
    wait_for(lambda: instance.trail() is None, "closed target remained in trail persistence")
    save_frame(instance, "06-closed-target")
    click(trace)
    key("Alt_L", "grave")
    time.sleep(0.24)
    assert instance.workspace() == FOCUS, "closed source jumped to a neighboring window"
    close_shortcut(instance)
    wait_for(lambda: instance.input_focus() == instance.ids["terminal"], "closed-target dismiss changed input focus")

    # Direct keyboard invocation has no chip. On B, Left+Enter switches to A, and Alt+` returns to exact Terminal.
    instance.run(*instance.direct_command, "--quit")
    wait_closed(instance)
    instance.keyboard_shortcut()
    direct_xid = wait_for(instance.panel, "direct invocation did not map")
    wait_for(lambda: instance.input_focus() == direct_xid, "direct invocation did not focus")
    time.sleep(0.37)
    save_frame(instance, "07-keyboard")
    key("Left")
    key("Return")
    wait_for(lambda: instance.workspace() == STUDIO, "direct keyboard did not switch to A")
    wait_for(lambda: instance.trail() and instance.trail()["window"] == str(instance.ids["terminal"]),
             "direct keyboard did not remember Terminal")
    wait_for(lambda: instance.input_focus() == direct_xid, "direct panel did not regain keyboard input after switching")
    key("Alt_L", "grave")
    instance.check_arrival("terminal", FOCUS)
    wait_closed(instance)

    # Supply an absolute missing socket. Prove the diagnostic and the visible panel both stay safe.
    missing = instance.root / "missing.sock"
    saved = instance.env["I3SOCK"]
    instance.env["I3SOCK"] = str(missing)
    try:
        diagnostic = instance.run(str(instance.options.app), "--probe", check=False)
        assert diagnostic.returncode == 1 and json.loads(diagnostic.stdout)["connected"] is False
        standalone = instance.spawn("absent.log", *instance.direct_command, "--standalone")
        unavailable_xid = wait_for(instance.panel, "disconnected panel did not map")
        wait_for(lambda: instance.input_focus() == unavailable_xid, "disconnected panel did not focus")
        time.sleep(0.37)
        save_frame(instance, "08-no-ipc")
        key("Escape")
        wait_closed(instance)
        assert standalone.wait(timeout=3) == 0
    finally:
        instance.env["I3SOCK"] = saved
    assert instance.workspace() == FOCUS and instance.active_window() == instance.ids["terminal"]
    return {
        "phases": phases, "repeat_open": retry, "repeat_direct_open": direct_timings,
        "panel_geometry": physical, "escape_release_ms": release_ms,
        "rapid_commit_observed_ms": [round(seconds * 1000, 1) for seconds in rapid],
        "checks": ["mouse: switch and exact XID return", "Esc during opening releases focus",
                   "click during retreat reverses", "rapid B-A-B", "closed overlay passes through clicks",
                   "closed remembered XID never substitutes neighbor", "keyboard switch and exact XID return",
                   "missing IPC shows available dismissal and sends no focus change"],
    }


def examine_drawable(instance):
    open_shortcut(instance)
    x, y, width, height = instance.panel_geometry()
    capture = instance.capture
    if instance.options.mode == "candidate":
        time.sleep(WAIT)
        capture.click(point_in_panel(instance, 86, 33))
        time.sleep(0.06)
        save_frame(instance, "opening")
    time.sleep(WAIT)
    save_frame(instance, "desktop")
    root, capture.root = capture.root, instance.panel()
    try:
        # XGetImage of this application's redirected window, beside the composited root.
        image = capture.capture((0, 0, width, height))
        support.png(instance.output / "drawable.png", image, width, height)
    finally:
        capture.root = root
    if capture.compositor():
        composite = support.library("Xcomposite", "*-libxcomposite-*/lib/libXcomposite.so.1")
        composite.XCompositeGetOverlayWindow.argtypes = [ctypes.c_void_p, ctypes.c_ulong]
        composite.XCompositeGetOverlayWindow.restype = ctypes.c_ulong
        composite.XCompositeReleaseOverlayWindow.argtypes = [ctypes.c_void_p, ctypes.c_ulong]
        capture.root = composite.XCompositeGetOverlayWindow(capture.d, root)
        try:
            frame = capture.capture(instance.canvas)
            support.png(instance.output / "compositor-drawable.png", frame, *instance.canvas[2:])
        finally:
            capture.root = root
            composite.XCompositeReleaseOverlayWindow(capture.d, root)
    result = {"panel_geometry": (x, y, width, height), "repeat_open": [],
              "checks": ["captured both root and Forma drawable"]}
    if instance.options.try_randr:
        randr = instance.run("xrandr", "--current").stdout
        output = next(line.split()[0] for line in randr.splitlines() if " connected " in line)
        transform = instance.run("xrandr", "--output", output, "--scale", "1.25x1.25", check=False)
        result["randr_125_percent"] = {"returncode": transform.returncode, "stderr": transform.stderr}
        if transform.returncode == 0:
            try:
                time.sleep(0.3)
                save_frame(instance, "randr-125-percent")
            finally:
                instance.run("xrandr", "--output", output, "--scale", "1x1")
    return result



def measure_summary(data):
    for series, summary in (("repeat_open", "measured_open"), ("repeat_direct_open", "measured_direct_open")):
        data[summary] = {}
        for field in ("first_pixel_ms", "landing_ms"):
            values = [one[field] for one in data.get(series, []) if one[field] is not None]
            if values:
                data[summary][field] = {
                    "median": round(statistics.median(values), 1), "min": min(values), "max": max(values), "n": len(values)
                }


def main():
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("--app", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--mode", choices=("baseline", "candidate"), default="baseline")
    parser.add_argument("--app-arg", action="append", default=[])
    parser.add_argument("--panel-title", default=PANEL)
    parser.add_argument("--picom", type=Path)
    parser.add_argument("--picom-arg", action="append", default=[])
    parser.add_argument("--ffmpeg", default="")
    parser.add_argument("--qt-scale", type=float, default=1)
    parser.add_argument("--xft-dpi", type=int, default=96)
    parser.add_argument("--server-dpi", type=int, default=96)
    parser.add_argument("--width", type=int, default=1440)
    parser.add_argument("--height", type=int, default=900)
    parser.add_argument("--repeat", type=int, default=0)
    parser.add_argument("--reduced", action="store_true")
    parser.add_argument("--software", action="store_true")
    parser.add_argument("--examine-drawable", action="store_true")
    parser.add_argument("--try-randr", action="store_true")
    options = parser.parse_args()
    options.app = options.app.resolve()
    options.out = options.out.resolve()
    if options.picom:
        options.picom = options.picom.resolve()
    options.out.mkdir(parents=True, exist_ok=True)
    for dependency in ("Xvfb", "xauth", "xset", "xsetroot", "xrdb", "xterm", "xprop", "xdotool", "i3", "i3-msg"):
        if not shutil.which(dependency):
            parser.error(f"missing executable {dependency}")
    assert support.library("X11", "*-libx11-*/lib/libX11.so.6").XInitThreads()
    with fixture(options, options.out) as instance:
        route = examine_drawable if options.examine_drawable else run_candidate if options.mode == "candidate" else run_baseline
        data = route(instance)
        measure_summary(data)
        data["fixture"] = {"x11": instance.env["DISPLAY"], "geometry": f"{options.width}x{options.height}",
                           "qt_scale": options.qt_scale, "xft_dpi": options.xft_dpi, "server_dpi": options.server_dpi,
                           "picom": instance.capture.compositor(), "reduced_motion": options.reduced,
                           "randr": instance.run("xrandr", "--current").stdout.splitlines()[0],
                           "app": str(options.app)}
        assert not options.picom or data["fixture"]["picom"], "Picom lost the compositor selection during the route"
        (options.out / "qa.json").write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        print(json.dumps(data["fixture"], ensure_ascii=False))
        print("\n".join("PASS " + check for check in data["checks"]))


if __name__ == "__main__":
    main()
