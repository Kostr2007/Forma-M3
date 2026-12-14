"""Exercise status-only scenes. Only synthetic state names are logged."""

import json
import time
from pathlib import Path

from lab import app, dark, frame, opts, out, pause, qa, reduced, setup, wait, width
from PIL import Image, ImageChops


def exercise(t, tool):
    folder = out / tool
    folder.mkdir()
    log = folder / "state.log"
    scene = Path("tools/entry-lab", tool + ".qml").resolve(strict=True)
    t.focus("editor")
    process = t.spawn(
        str(log),
        str(app),
        "--qml",
        str(scene),
        *(["--reduced-motion"] if reduced else []),
    )
    xid = wait(
        lambda: (
            t.search("--name", "Forma" + tool + "Lab")
            or (process.poll() is not None and -1)
        ),
        "scene",
    )
    assert xid != -1, log.read_text()
    wait(lambda: t.input_focus() == xid, "window focus")
    pause(0.4)
    key = t.capture.send_keys
    t.command(f"[id={xid}] fullscreen enable")
    pause(0.35)
    _, _, w, h = t.capture.geometry(xid)
    assert w == width
    rows = []
    phase = "setup"

    def snap(label, delay=0.07):
        pause(delay)
        assert t.input_focus() == xid
        f = frame(t)
        taken = round((time.monotonic() - start) * 1000, 1)
        f.save(folder / (label + "-all.png"))
        r = min(213, w // 2)
        crop = f.crop((w // 2 - r, h // 2 - 248, w // 2 + r, h // 2 + 248))
        crop.save(folder / (label + ".png"))
        rows.append([phase, label, taken])
        return crop.tobytes()

    start = time.monotonic()
    key("F1")
    snap("reference")
    key("F1")
    idle = snap("idle")
    assert idle == snap("still", 0.25)
    if tool == "Greeter":
        key("Tab")
        pause(0.07)
        key("Tab")
        pause(0.07)
        key("space")
        snap("session")
        key("Escape")
        pause(0.07)
    start = time.monotonic()
    phase = "submit"
    shots = []
    r = min(213, w // 2)
    by = h // 2 + (120 if tool == "Greeter" else 124)
    box = (w // 2 - r, by - 42, 2 * r, 84)
    key("Return")
    while time.monotonic() - start < 0.62:
        im = frame(t, box)
        shots.append((round((time.monotonic() - start) * 1000, 1), im))
        if len(shots) == 8:
            key("Return")
        pause(0.012)
    settled = snap("sent", 0.03)
    crossings = []
    for ms, im in shots:
        diff = ImageChops.difference(im, shots[-1][1]).getbbox()
        if diff and diff[1] >= 64:
            crossings.append((ms, im, diff))
    print(tool, "sweep", len(crossings), [q[0] for q in crossings[::5]], flush=True)
    assert not crossings if reduced else len(crossings) >= 3
    if crossings:
        assert 310 < crossings[-1][0] < 520
        assert crossings[-1][2][2] > crossings[0][2][0] + 100
    seq = [shots[0][1]] + [q[1] for q in crossings] + [shots[-1][1]]
    strip = Image.new("RGB", (r * 2, 84 * 6))
    for j in range(6):
        strip.paste(seq[round(j * (len(seq) - 1) / 5)], (0, 84 * j))
    strip.save(folder / "sweep.png")
    (folder / "beam.json").write_text(
        json.dumps([(ms, delta) for ms, im, delta in crossings])
    )
    ink = (51, 33, 72) if dark else (255, 255, 255)
    assert (
        sum(
            px == ink
            for px in shots[-1][1].crop((80, 32, r * 2 - 80, 52)).get_flattened_data()
        )
        > 18
    ), "button ink"

    pause(max(0, 1.87 - (time.monotonic() - start)))
    assert settled == snap("short", 0)
    waiting = snap("waiting", 0.31)
    assert waiting != settled
    assert (waiting == snap("orb", 0.24)) == reduced
    key("F2")
    failed = snap("error")
    assert failed == snap("error-still", 0.24)
    start = time.monotonic()
    phase = "recovery"
    t.capture.click((w // 2, h // 2 + (120 if tool == "Greeter" else 124)))
    pause(0.09)
    key("F3")
    snap("offline")
    key("Return")
    pause(0.07)
    key("Escape")
    cancelled = snap("cancel")
    key("F4")
    assert cancelled == snap("late")
    key("Return")
    pause(0.1)
    key("F5")
    snap("retry")
    assert "phase done" not in log.read_text()
    key("F4")
    success = snap("success")
    assert success == snap("final", 0.3)
    events = log.read_text().splitlines()
    print(tool, events[:20], flush=True)
    states = [x.split("phase ")[1].split()[0] for x in events if "phase " in x]
    assert states == [
        "sent",
        "waiting",
        "denied",
        "sent",
        "unavailable",
        "sent",
        "idle",
        "sent",
        "done",
    ], events
    assert not any("blurred" in x or "Error" in x or "Warning" in x for x in events), (
        events
    )
    (folder / "timing.json").write_text(json.dumps(rows, indent=2))
    process.terminate()
    process.wait(timeout=3)
    wait(lambda: t.input_focus() == t.ids["editor"], "restore task")


with qa["fixture"](opts, out) as t:
    setup(t)
    for tool in ("Greeter", "Locker"):
        exercise(t, tool)
