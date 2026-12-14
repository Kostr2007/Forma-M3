import json
import sys

from lab import app, frame, opts, out, pause, qa, reduced, setup, wait, width

with qa["fixture"](opts, out) as t:
    prefs = setup(t)
    t.spawn(
        "forma.log",
        str(app),
        "--bar",
        "--resident",
        "--components",
        "workspaces,overview,shelf,quickSettings,layouts,power,calendar,network,sound,notifications,controls",
        *(["--reduced-motion"] if reduced else []),
    )
    wait(lambda: t.search("--name", "^Forma · Панель i3$"), "dock")
    panel = wait(t.panel, "panel")
    t.focus("editor")
    pause(0.58)
    key = t.capture.send_keys
    ids = {}

    def snap(n, delay=0.38):
        pause(delay)
        ids[n] = (
            "panel"
            if t.input_focus() == panel
            else "task"
            if t.input_focus() == t.ids["editor"]
            else "other"
        )
        frame(t).save(out / (n + "-all.png"))
        frame(t, (max(0, width - 555), 53, min(555, width), 644)).save(
            out / (n + ".png")
        )

    t.capture.click((width - (84 if width > 600 else 66), 30))
    wait(lambda: t.input_focus() == panel, "controls")
    snap("quick")
    key("Right")
    snap("mid", 0.07)
    snap("sound")
    key("End")
    snap("notifications")
    key("Left")
    snap("theme")
    for _ in range(3):
        key("Tab")
    snap("origin", 0.08)
    key("Return")
    snap("preferences")
    key("Escape")
    snap("back")
    print(ids, flush=True)
    if "before" not in sys.argv:
        assert ids["back"] == "panel"
    if ids["back"] == "panel":
        key("Return")
        snap("again")
        key("Escape")
        pause(0.3)
        key("Escape")
        snap("task")
    t.run(str(app), "--show", "quickSettings")
    wait(lambda: t.input_focus() == panel, "settings")
    snap("direct")
    key("Tab")
    key("Tab")
    key("Return")
    snap("level")
    key("Tab")
    key("End")
    pause(0.2)
    assert "volume=100" in prefs.read_text()
    key("Tab")
    key("Right")
    snap("color")
    key("Escape")
    snap("direct-exit")
    t.capture.click((width - (84 if width > 600 else 66), 30))
    wait(lambda: t.input_focus() == panel, "controls")
    pause(0.45)
    t.capture.click((width - 400 if width > 600 else 103, 480))
    snap("summary")
    key("Right")
    key("Right")
    pause(0.32)
    t.capture.click((width - 253 if width > 600 else 167, 350))
    snap("mouse")
    key("Escape")
    snap("mouse-back")
    if ids["mouse-back"] == "panel":
        t.capture.send_keys("Shift_L", "Tab")
        snap("previous")
        key("Escape")
        snap("mouse-exit")
    assert ids["direct-exit"] == "task" and "sound=true" in prefs.read_text()
    if "before" not in sys.argv:

        def pixels(name):
            return (out / (name + ".png")).read_bytes()

        assert pixels("origin") == pixels("back")
        assert pixels("preferences") == pixels("again")
        if reduced:
            assert pixels("mid") == pixels("sound")
        assert ids["task"] == ids["mouse-exit"] == "task"
        assert ids["mouse-back"] == ids["again"] == "panel"
        assert "tone=leaf" in prefs.read_text()
    print(prefs.read_text(), ids, flush=True)
    (out / "ids.json").write_text(json.dumps(ids, indent=2))
