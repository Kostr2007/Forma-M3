#!/usr/bin/env python3
"""Run from the checkout: python tests/forma-sound-x11.py APP OUTPUT PICOM [reduced|edges|baseline|levels].

Requires numpy, i3, Xvfb, Picom, PipeWire and WirePlumber 0.5 policy profile.
Supply a fresh output directory and the isolated compositor config."""

import json
import socket, struct
import os
import runpy
import shutil
import subprocess
import sys
import threading
import time
import wave
from pathlib import Path
from types import SimpleNamespace

import numpy as np

now = time.monotonic
pause = time.sleep
root = Path.cwd()
helpers = runpy.run_path(str(root / "tests/forma-dock-x11.py"))
qa = helpers["qa"]
wait = qa["wait_for"]
app = str(Path(sys.argv[1]).resolve())
out = Path(sys.argv[2]).resolve()
out.mkdir(exist_ok=False, parents=True)
mode = sys.argv[4] if len(sys.argv) > 4 else "normal"
opts = SimpleNamespace(
    app=Path(app),
    out=out,
    picom=Path(sys.argv[3]).resolve(),
    qt_scale=1,
    xft_dpi=96,
    server_dpi=96,
    width=1440,
    height=850,
    picom_arg=[],
    app_arg=[],
    software=False,
    reduced=mode == "reduced",
    mode="candidate",
    panel_title=qa["PANEL"],
)
assert qa["support"].library("X11", "*-libx11-*/lib/libX11.so.6").XInitThreads()


def wav(path, pcm):
    with wave.open(str(path), "wb") as w:
        w.setparams((1, 2, 48000, 0, "NONE", ""))
        w.writeframes(pcm)


def spawn_pipe(*args):
    with (out / "pipe.log").open("a") as log:
        p = subprocess.Popen(
            args,
            env=t.env,
            stdout=subprocess.PIPE,
            stderr=log,
            start_new_session=True,
            bufsize=0,
        )
    t.processes.append(p)
    return p


def audio():
    rt = Path(t.env["XDG_RUNTIME_DIR"])
    t.env.update(
        PIPEWIRE_RUNTIME_DIR=str(rt),
        PIPEWIRE_REMOTE="pipewire-0",
        PULSE_SERVER="unix:" + str(rt / "no-pulse"),
        DBUS_SYSTEM_BUS_ADDRESS="unix:path=" + str(rt / "no-system"),
    )
    for k in [
        "PIPEWIRE_CONFIG_DIR",
        "PIPEWIRE_CONFIG_NAME",
        "WIREPLUMBER_CONFIG_DIR",
        "PIPEWIRE_PROPS",
        "PULSE_RUNTIME_PATH",
    ]:
        t.env.pop(k, None)
    # No hardware discovery: stock daemon with a virtual sink, policy-only manager.
    conf = (
        Path(shutil.which("pipewire")).resolve().parents[1]
        / "share/pipewire/pipewire.conf"
    )
    settings = conf.read_text().replace(
        "context.objects = [",
        """context.objects = [
    { factory = adapter args = {
        factory.name = support.null-audio-sink
        media.class = Audio/Sink
        node.name = forma-null
        audio.position = [ MONO ]
        audio.rate = 48000
        node.description = FormaTest
    } }""",
    )
    assert "forma-null" in settings
    (rt / "isolated.conf").write_text(settings)
    t.spawn("graph.log", "pipewire", "-c", str(rt / "isolated.conf"))
    wait(lambda: (rt / "pipewire-0").exists(), "private PipeWire")
    t.spawn("policy.log", "wireplumber", "-p", "policy")
    wait(
        lambda: "forma-null:monitor_MONO" in t.run("pw-link", "-o").stdout,
        "virtual monitor port",
        timeout=9,
    )
    nodes = [
        o["info"]["props"]
        for o in json.loads(t.run("pw-dump").stdout)
        if o["type"] == "PipeWire:Interface:Node"
    ]
    assert [
        n.get("node.name") for n in nodes if n.get("media.class") == "Audio/Sink"
    ] == ["forma-null"], nodes
    print("nodes", [n.get("node.name") for n in nodes], flush=True)
    p = spawn_pipe(
        "pw-record",
        "-P",
        "{ stream.capture.sink = true }",
        "--target",
        "forma-null",
        "--latency",
        "128",
        "--channels",
        "1",
        "--rate",
        "48000",
        "--format",
        "s16",
        "--raw",
        "-",
    )

    def reader():
        while raw := p.stdout.read(8192):
            chunks.append((now(), raw))

    threading.Thread(target=reader, daemon=True).start()
    wait(lambda: len(chunks) > 5, "first PCM buffers", timeout=9)
    print(t.run("pw-link", "-l").stdout[:270], len(chunks), flush=True)
    return p


# Never reuse a desktop bus, display or audio server.
os.environ.update(
    PIPEWIRE_REMOTE="forma-test-off",
    PULSE_SERVER="unix:/no-such-pulse",
    DBUS_SYSTEM_BUS_ADDRESS="unix:path=/no-such-bus",
)
with qa["fixture"](opts, out) as t:
    cfg = Path(t.env["XDG_CONFIG_HOME"])
    (cfg / "eww").mkdir()
    helpers["fixture_commands"](t, cfg / "eww")
    for cmd in (
        "m3-popup",
        "wpctl",
        "pavucontrol",
        "m3-toggle",
        "nm-connection-editor",
        "dunstctl",
    ):
        (t.root / "fixture-bin" / cmd).symlink_to("fixture-command")
    t.env["DBUS_SYSTEM_BUS_ADDRESS"] = "unix:path=" + str(t.root / "no-system")
    if mode == "levels":
        # Fake wpctl and the continuous m3-eww feed agree on one private state file.
        command = t.root / "fixture-bin/fixture-command"
        command.write_text(
            command.read_text().replace(
                "elif name=='m3-eww':",
                """elif name=='wpctl':
    f=root/'level.json'
    obj=json.loads(f.read_text())
    if args[0]=='set-mute':obj['muted']=not obj['muted']
    else:
        n=int(args[-1].strip('%'))
        if n==100:sys.exit(1)
        obj['mic' if 'SOURCE' in args[-2] else 'vol']=n
    tmp=root/'new.json'
    tmp.write_text(json.dumps(obj));tmp.replace(f)
elif name=='m3-eww' and args==['audio']:
    import time
    last=''
    while True:
        obj=(root/'level.json').read_text()
        if last!=obj: print(obj,flush=True);last=obj
        time.sleep(.015)
elif name=='m3-eww':""",
            )
        )
        state = t.root / "level.json"
        state.write_text(json.dumps(dict(vol=48, mic=71, micmuted=False, muted=False)))
    chunks = []
    p = audio()
    t.env.pop("FORMA_SPACE_DISTANCE", None)
    with (t.root / "i3.conf").open("a") as f:
        f.write("set $mod Mod4\n")
        for k in range(1, 11):
            f.write(f"bindsym $mod+{k % 10} workspace number {k}\n")
    t.command("reload")
    if mode == "edges":
        t.env["FORMA_SPACE_DISTANCE"] = "1"
        for k in range(3, 6):
            t.command(f"workspace number {k}")
            t.term(str(k), f"Test {k}", "#302937", "#f2dfe4", str(k))
    t.focus("editor")
    (cfg / "Forma").mkdir()
    prefs = cfg / "Forma/Desktop.conf"
    prefs.write_text("[General]\nsound=true\nvolume=70\ndark=true\n")
    t.env["QT_FORCE_STDERR_LOGGING"] = "1"
    t.spawn(
        "forma.log",
        app,
        "--bar",
        "--resident",
        "--components",
        "workspaces,overview,shelf,quickSettings,layouts,power,calendar,network,sound,notifications,controls",
        *(["--reduced-motion"] if opts.reduced else []),
    )
    wait(lambda: t.search("--name", "^Forma · Панель i3$"), "dock")
    panel = wait(t.panel, "panel")
    pause(0.68)
    key = t.capture.send_keys
    click = t.capture.click

    # Keep the continuous monitor, plus per-action spans. Seeding sound=true must
    # be silent through initial workspace discovery and event subscription.
    events = []
    sock = socket.socket(socket.AF_UNIX)
    sock.connect(t.env["I3SOCK"])

    def recv():
        def take(n):
            b = b""
            while len(b) < n:
                v = sock.recv(n - len(b))
                if not v:
                    raise EOFError
                b += v
            return b

        header = take(14)
        l, ty = struct.unpack("=II", header[6:])
        return (ty, json.loads(take(l)))

    payload = b'["workspace"]'
    sock.sendall(b"i3-ipc" + struct.pack("=II", len(payload), 2) + payload)
    assert recv()[1]["success"]

    def watch():
        try:
            while True:
                ty, msg = recv()
                if msg.get("change") == "focus":
                    record = {"at": now()}
                    for k in ("old", "current"):
                        row = msg.get(k) or {}
                        record[k] = {
                            p: row.get(p) for p in ("id", "num", "name", "output")
                        }
                    events.append(record)
        except (EOFError, OSError):
            pass

    threading.Thread(target=watch, daemon=True).start()

    def go(kind, target):
        if kind == "mouse":
            click((123 + (target - 1) * 36, 30))
        elif kind == "key":
            key("Super_L", str(target))
        elif kind == "ipc":
            t.command("workspace number " + str(target))

    samples = {}
    timing = {}

    def act(label, fun, target=1, duration=0.47):
        start = len(chunks)
        startTime = now()
        first = len(events)
        fun()
        pause(duration)
        assert t.workspace().split(":")[0] == str(target), label
        assert len(chunks) > start and p.poll() is None, (
            "monitor stopped during " + label
        )
        samples[label] = b"".join(b for _, b in chunks[start:])

        pcm = np.frombuffer(samples[label], "<i2")
        audible = np.flatnonzero(abs(pcm) > 4)
        attack = None
        if len(audible):
            count = 0
            for ts, b in chunks[start:]:
                count += len(b) // 2
                if count > audible[0]:
                    attack = ts - (count - audible[0]) / 48000
                    break
        timing[label] = dict(
            events=events[first:],
            start=startTime,
            attack=attack,
            peak=int(abs(pcm).max()),
        )
        (out / "events.json").write_text(json.dumps(timing, indent=2))

    assert not any(b.strip(b"\x00") for _, b in chunks)

    def reference(cue, level=70):
        with wave.open(
            str(opts.app.parent.parent / "share/forma-workspace-panel" / (cue + ".wav"))
        ) as w:
            pcm = np.frombuffer(w.readframes(w.getnframes()), "<i2")
        return np.trunc(pcm.astype(float) * level / 100).astype("<i2").tobytes()

    if mode == "edges":
        report = []
        for count in (5, 6):
            if count == 6:
                t.command("workspace number 6")
                t.term("6", "Test 6", "#302937", "#f2dfe4", "6")
                pause(0.6)
            for method in ("key", "mouse"):
                for src, dest, cue in [
                    (5, 2, "back"),
                    (5, 1, "back"),
                    (1, 5, "far"),
                    (1, 2, "near"),
                    (2, 1, "near"),
                ]:
                    act("setup", lambda: key("Super_L", str(src)), src, 0.32)
                    spaces = json.loads(t.run("i3-msg", "-t", "get_workspaces").stdout)
                    order = [w["num"] for w in spaces]
                    assert (
                        order == list(range(1, count + 1))
                        and len({w["output"] for w in spaces}) == 1
                    )
                    label = f"{count}_{method}_{src}_{dest}"
                    act(label, lambda: go(method, dest), dest, 0.35)
                    pcm = samples[label]
                    assert pcm.count(reference(cue)) == 1 and not pcm.replace(
                        reference(cue), b""
                    ).strip(b"\0"), label
                    e = timing[label]["events"]
                    assert len(e) == 1 and (
                        e[0]["old"]["num"],
                        e[0]["current"]["num"],
                    ) == (src, dest)
                    report.append(dict(label=label, order=order, exactPCM=cue))
                act("repeat", lambda: go(method, 1), 1, 0.25)
                assert (
                    not samples["repeat"].strip(b"\0")
                    and not timing["repeat"]["events"]
                )
        wav(
            out / "pairs.wav",
            b"".join(
                samples["5_key_" + suffix] for suffix in ("5_2", "5_1", "1_5", "1_2")
            ),
        )
        print(report)
        (out / "edges.json").write_text(json.dumps(report, indent=2))
        wav(out / "edges.wav", b"".join(v for k, v in samples.items() if k != "setup"))
        sys.exit(0)

    if mode == "levels":
        act("full", lambda: t.run(app, "--show", "controls"))
        act("sound", lambda: key("Right"))
        act("speaker", lambda: click((1240, 256)))
        assert json.loads(state.read_text())["vol"] != 48
        act("mic", lambda: click((1010, 346)))
        assert json.loads(state.read_text())["mic"] != 71
        act("failed", lambda: key("End"), duration=0.85)
        act("mute", lambda: click((1025, 402)))
        assert json.loads(state.read_text())["muted"]
        act("return", lambda: key("Escape"))
        assert t.input_focus() == t.ids["editor"]
        for name, data in samples.items():
            wav(out / (name+".wav"),data)
            cue = {"full":"open","return":"close","speaker": "settle", "mic": "micEnd", "mute": "switch"}.get(name)
            if cue:
                assert data.count(reference(cue)) == 1 and not data.replace(
                    reference(cue), b""
                ).strip(b"\0"), name
            else:
                assert not data.strip(b"\0"), name
        wav(out / "levels.wav", b"".join(samples.values()))
        print("levels confirmed")
        sys.exit(0)

    act("mouse", lambda: click((158, 30)), 2)
    act("sameButton", lambda: click((158, 30)), 2)
    act("back1", lambda: key("Super_L", "1"))
    act("keyboard", lambda: key("Super_L", "2"), 2)
    act(
        "held",
        lambda: t.run(
            "xdotool",
            "keydown",
            "Super_L",
            "keydown",
            "2",
            "sleep",
            "0.86",
            "keyup",
            "2",
            "keyup",
            "Super_L",
        ),
        2,
    )
    act("back2", lambda: t.command("workspace number 1"))
    act("ipc", lambda: t.command("workspace number 2"), 2)
    act("back3", lambda: click((123, 30)))

    def burst():
        for workspace in ("2", "3", "1"):
            key("Super_L", workspace)
            pause(0.026)

    act("burst", burst)
    act("focusWindow", lambda: t.focus("files"))
    act("refocusEditor", lambda: t.focus("editor"))
    act("open", lambda: click((429, 30)))
    assert t.input_focus() == panel
    act("cancel", lambda: key("Escape"))
    assert t.input_focus() == t.ids["editor"]

    def preferences():
        t.capture.move((1358, 30))
        t.run("xdotool", "click", "3")

    act("settings", preferences)
    act("off", lambda: click((1030, 269)))
    assert "sound=false" in prefs.read_text()
    act("escape", lambda: key("Escape"))
    act("muted", lambda: key("Super_L", "2"), 2)
    act("mutedReturn", lambda: click((123, 30)))
    act("again", preferences)
    act("switch", lambda: click((1030, 269)))
    act("contact", lambda: click((1145, 500)))
    act("unchanged", lambda: click((1145, 500)))
    act("disabled", lambda: click((1060, 413)))
    act("hover", lambda: t.capture.move((1200, 347)))

    def level_is(value):
        return f"volume={value}" in prefs.read_text().splitlines()

    act("low", lambda: click((1014, 349)))
    wait(lambda: level_is(13), "slider did not acquire the expected level")
    act("end", lambda: key("End"))
    wait(lambda: level_is(100), "End did not set full volume")

    def drag():
        t.capture.move((1378, 349))
        t.run("xdotool", "mousedown", "1")
        for x in range(1378, 1000, -4):
            t.capture.move((x, 349))
            pause(0.009)
        t.run("xdotool", "mouseup", "1")

    act("drag", drag)
    act("home", lambda: key("Home"))
    wait(lambda: level_is(0), "Home did not set zero volume")
    act("close", lambda: key("Escape"))
    act("zero", lambda: key("Super_L", "2"), 2)
    act("zeroReturn", lambda: click((123, 30)))
    assert t.input_focus() == t.ids["editor"]
    wav(out / "monitor.wav", b"".join(b for _, b in chunks))

    wav(
        out / "ui.wav",
        b"".join(samples[k] for k in ("contact", "switch", "low", "end", "drag")),
    )
    if mode == "baseline":
        assert samples["switch"].count(reference("contact")) == 1
        assert samples["contact"].count(reference("contact")) == 1
        assert not any(samples[k].strip(b"\0") for k in ("low", "end", "drag"))
        sys.exit(0)
    ok = {}
    for name, data in samples.items():
        cue = (
            "space"
            if name in ("mouse", "keyboard", "ipc", "back1", "back2", "back3")
            else "open" if name in ("open", "settings") else "close" if name == "cancel" else name
            if name in ("contact", "switch")
            else "uiEnd"
            if name in ("low", "end")
            else None
        )
        if name == "drag":
            pcm = np.frombuffer(data, "<i2")
            starts = np.flatnonzero(abs(pcm) > 4)
            attacks = starts[np.diff(starts, prepend=-48000) > 2200]
            print("drag attacks", attacks / 48, flush=True)
            assert 2 <= len(attacks) <= 11
            assert np.all(np.diff(attacks[:-1]) > 3500)
            ok[name] = len(attacks)
            continue
        if name == "burst":
            assert [e["current"]["num"] for e in timing[name]["events"]] == [2, 3, 1]
            # One shortened endpoint, no queued confirmation after it.
            assert data.count(reference("short")) == 1
            assert not data.split(reference("short"))[-1].strip(b"\x00")
            assert reference("space") not in data
            ok[name] = "short"
            continue
        if cue:
            match = reference(cue, {"low": 13, "end": 100}.get(name, 70))
            assert data.count(match) == 1 and not data.replace(match, b"").strip(
                b"\x00"
            ), name
        else:
            assert not data.strip(b"\x00"), name
        ok[name] = cue or "silent"
    (out / "result.json").write_text(json.dumps(ok, indent=2))
    print(json.dumps(ok))
