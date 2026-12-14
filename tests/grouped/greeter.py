"""Only the non-authenticating greeter theme preview. Never start the display manager."""

from lab import opts, out, qa, setup, frame, pause
from pathlib import Path
import sys
import os

with qa["fixture"](opts, out) as t:
    setup(t)
    process = t.spawn(
        "preview.log",
        "sddm-greeter-qt6",
        "--test-mode",
        "--theme",
        str(
            Path(
                "/etc/nixos/modules/sddm"
                if "before" in sys.argv
                else os.getenv("FORMA_TEST_THEME", "tools/session/greeter")
            ).resolve()
        ),
    )
    pause(1.7)
    assert process.poll() is None
    frame(t).crop((0, 540, 300, 850)).save(out / "idle.png")
    if "before" in sys.argv:
        t.capture.click((58, 802))
    else:
        t.capture.send_keys("F6")
    pause(0.52)
    frame(t).crop((0, 540, 300, 850)).save(out / "sessions.png")
    t.capture.send_keys("Escape")
    t.capture.move((450, 700))
    pause(0.4)
    frame(t).crop((0, 540, 300, 850)).save(out / "back.png")
    assert (out / "idle.png").read_bytes() == (out / "back.png").read_bytes()
    assert (out / "sessions.png").read_bytes() != (out / "back.png").read_bytes()
