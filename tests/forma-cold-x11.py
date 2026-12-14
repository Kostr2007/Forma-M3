#!/usr/bin/env python3
"""Run from the checkout: python tests/forma-cold-x11.py APP OUTPUT PICOM.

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
root = Path(__file__).resolve().parents[1]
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
    import shlex
    from PIL import Image
    shutil.copytree(Path.home()/'.config/rofi/themes',cfg/'rofi/themes',symlinks=False,ignore_dangling_symlinks=True)
    if os.getenv("LIGHT"):
        pal=cfg/'rofi/themes/m3-palette.rasinc'
        pal.write_text((root/'tests/forma-m3-routes-x11.py').read_text().split('palette.write_text("""')[1].split('"""')[0])
    if os.getenv("SLOW"):
        shim=t.root/'fixture-bin/pw-play'
        shim.write_text("#!/bin/sh\nsleep 0.04\nexec "+shutil.which('pw-play')+' "$@"\n')
        shim.chmod(0o755)
    t.env["FORMA_DOCK_ROFI"]=str(t.root/"missing-rofi") if os.getenv("FAIL") else os.environ["FORMA_DOCK_ROFI"]
    with (t.root/'i3.conf').open('a') as f: f.write('bindsym Mod4+space exec --no-startup-id '+shlex.join([app,'--show','rofiKeyboard'])+'\n')
    t.command("reload")
    if mode == "edges":
        t.env["FORMA_SPACE_DISTANCE"] = "1"
        for k in range(3, 6):
            t.command(f"workspace number {k}")
            t.term(str(k), f"Test {k}", "#302937", "#f2dfe4", str(k))
    t.focus("editor")
    (cfg / "Forma").mkdir()
    prefs = cfg / "Forma/Desktop.conf"
    prefs.write_text("[General]\nsound="+os.getenv("SOUND","true")+"\nvolume="+os.getenv("LEVEL","70")+"\ndark="+("false" if os.getenv("LIGHT") else "true")+"\n")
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


    def snap(name):
        Image.frombytes('RGB',(1440,600),bytes(t.capture.capture((0,0,1440,600))),'raw','BGRX').save(out/(name+'.png'))
    dest=Path(t.env['XDG_DATA_HOME'])/'applications'
    icon=t.root/'synthetic.png'
    Image.new("RGB",(24,24),"#7f6aac").save(icon)
    for j in range(10):
        (dest/f"a{j}.desktop").write_text(f"[Desktop Entry]\nName=A{j} Заметки\nType=Application\nIcon={icon}\nExec=true\n")
    if os.getenv("FAIL"):
        stub=t.root/"missing-rofi"
        stub.write_text("#!/bin/sh\nexit 1\n")
        stub.chmod(0o755)
    snap('bar')
    def run(label,fn):
        act(label,fn,duration=.58)
        snap(label)
        print(label,timing[label]['peak'],samples[label].count(reference('open')),samples[label].count(reference('launch')),flush=True)
        wav(out/(label+'.wav'),samples[label])
    for name in sys.argv[5:]:
        fn={'dock':lambda:click((45,30)), 'key':lambda:key('Super_L','space'), 'snd':lambda:click((int(os.getenv("VOL","1200")),30))}[name]
        for i in range(2):
            if i==0 and os.getenv('FRAMES'):
                def frames(label,fun):
                    fun()
                    start=now()
                    for j in range(20):
                        pause(.012)
                        snap(label+str(j))
                    print(label,now()-start)
                def show():frames(name+'open',fn)
                run(name+str(i),show)
                if name!='snd':
                    frames(name+'move',lambda:key('Down'))
                    key('Up');pause(.05);key('Down');pause(.28);snap(name+'reverse')
                frames(name+'exit',lambda:key('Escape'))
                pause(.22)
                continue
            run(name+str(i),fn)
            key('Escape');pause(.36)
            assert t.input_focus()==t.ids["editor"]
        if os.getenv('RAPID'):
            fn(); pause(.18); key('Escape'); pause(.06)
            run(name+'fast',fn);key('Escape');pause(.38)
    if os.getenv("ENTER"):
        key("Super_L","space");pause(.4)
        for ch in 'formademo':key(ch)
        key('Return')
        wait(lambda:(t.root/'search-launched').is_file(),'launch')
        wait(lambda:t.input_focus()==t.ids['editor'],'focus')
        print('ENTER OK')
    wav(out/'pairs.wav',b''.join(samples.values()))
