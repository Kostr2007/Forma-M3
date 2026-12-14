"""Small native proof runs. Always use the existing private Xvfb/i3 fixture."""

import os
import runpy
import sys
import time
from pathlib import Path
from types import SimpleNamespace

from PIL import Image

helpers = runpy.run_path("tests/forma-dock-x11.py")
qa = helpers["qa"]
wait = qa["wait_for"]
pause = time.sleep
assert qa["support"].library("X11", "*-libx11-*/lib/libX11.so.6").XInitThreads()
app = Path(sys.argv[1]).resolve(strict=True)
out = Path(sys.argv[2]).resolve()
out.mkdir(parents=True, exist_ok=False)
width = int(sys.argv[4])
reduced = "reduced" in sys.argv
dark = "dark" in sys.argv
opts = SimpleNamespace(
    app=app,
    out=out,
    picom=Path(sys.argv[3]).resolve(strict=True),
    qt_scale=1,
    xft_dpi=96,
    server_dpi=96,
    width=width,
    height=850,
    picom_arg=[],
    app_arg=[],
    software=False,
    reduced=reduced,
    mode="candidate",
    panel_title=qa["PANEL"],
)
os.environ.update(
    PIPEWIRE_REMOTE="forma-fixture-only",
    PULSE_SERVER="unix:/no-such-pulse",
    DBUS_SYSTEM_BUS_ADDRESS="unix:path=/no-such-system",
)


def setup(t):
    cfg = Path(t.env["XDG_CONFIG_HOME"])
    (cfg / "eww").mkdir()
    helpers["fixture_commands"](t, cfg / "eww")
    assert t.capture.compositor()
    t.env.update(
        QT_FORCE_STDERR_LOGGING="1",
        DBUS_SYSTEM_BUS_ADDRESS="unix:path=" + str(t.root / "no-system"),
    )
    for cmd in (
        "m3-popup",
        "paplay",
        "pw-play",
        "wpctl",
        "pavucontrol",
        "m3-toggle",
        "nm-connection-editor",
        "dunstctl",
    ):
        (t.root / "fixture-bin" / cmd).symlink_to("fixture-command")
    (cfg / "Forma").mkdir()
    prefs = cfg / "Forma/Desktop.conf"
    prefs.write_text("[General]\nsound=false\ndark=" + str(dark).lower() + "\n")
    t.run("setxkbmap", "-layout", "us")
    return prefs


def frame(t, box=None, pointer=False):
    box = box or t.canvas
    data = t.capture.video_frame(box) if pointer else t.capture.capture(box)
    return Image.frombytes("RGB", box[2:], bytes(data), "raw", "BGRX")
