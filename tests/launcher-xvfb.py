#!/usr/bin/env python3
"""Independent i3/Xvfb smoke test: use only the demo launcher and generated fixture apps."""
import argparse
import contextlib
import json
import os
from pathlib import Path
import re
import secrets
import shlex
import shutil
import signal
import statistics
import subprocess as sp
import tempfile
import time

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("app", type=lambda p: Path(p).resolve(strict=True))
parser.add_argument("output", type=lambda p: Path(p).resolve())
args = parser.parse_args()
args.output.mkdir(mode=0o700)
OUT = args.output
DELAY_MS = 1500
FRAME_TIMES = (0, 33, 56, 67, 100, 167, 220)
DIRECTIONS = ("right", "down", "left", "up", "down-right", "down-left", "up-right", "up-left")
START = "ТЕРМИНАЛ"
monotonic_ms = lambda: time.monotonic_ns() / 1e6


def require(condition, detail):
    if not condition:
        raise AssertionError(detail)


def await_(description, predicate, timeout=7):
    end = time.monotonic() + timeout
    while time.monotonic() < end:
        found = predicate()
        if found is not None and found is not False:
            return found
        time.sleep(0.015)
    raise TimeoutError(description)


@contextlib.contextmanager
def laboratory(temp):
    env = dict(os.environ)
    for var in ("DISPLAY", "WAYLAND_DISPLAY", "I3SOCK", "SESSION_MANAGER", "QT_PLUGIN_PATH",
                "QML2_IMPORT_PATH", "QML_IMPORT_PATH", "QT_LOGGING_RULES"):
        env.pop(var, None)
    for var, name in (("HOME", "home"), ("XDG_RUNTIME_DIR", "runtime"), ("XDG_CONFIG_HOME", "config"),
                      ("XDG_CONFIG_DIRS", "system-config"), ("XDG_DATA_HOME", "data"),
                      ("XDG_DATA_DIRS", "system-data"), ("XDG_CACHE_HOME", "cache"),
                      ("XDG_STATE_HOME", "state")):
        d = temp / name
        d.mkdir(mode=0o700)
        env[var] = str(d)
    env.update(XAUTHORITY=str(temp/"authority"), DBUS_SESSION_BUS_ADDRESS="unix:path="+str(temp/"no-bus"),
               QT_QPA_PLATFORM="xcb", QT_QUICK_BACKEND="software", QT_FORCE_STDERR_LOGGING="1",
               XDG_CURRENT_DESKTOP="i3", LANG="C.UTF-8", LC_ALL="C.UTF-8")
    (temp/"authority").touch(mode=0o600)
    procs = []
    def run(*cmd, **kw):
        return sp.run(cmd, env=env, text=True, timeout=12, capture_output=True, **kw)
    def popen(*cmd, **kw):
        p = sp.Popen(cmd, env=env, start_new_session=True, **kw)
        procs.append(p)
        return p
    try:
        display = next(x for x in range(230, 319)
                       if not Path(f"/tmp/.X{x}-lock").exists()
                       and not Path(f"/tmp/.X11-unix/X{x}").exists()
                       and f":{x}" != os.environ.get("DISPLAY", "").split(".", 1)[0])
        env["DISPLAY"] = f":{display}"
        run("xauth", "-f", env["XAUTHORITY"], "add", env["DISPLAY"], "MIT-MAGIC-COOKIE-1", secrets.token_hex(16)).check_returncode()
        with (OUT/"xvfb.log").open("w") as log:
            xvfb = popen("Xvfb", env["DISPLAY"], "-screen", "0", "1280x800x24", "-auth",
                         env["XAUTHORITY"], "-nolisten", "tcp", stdout=log, stderr=log)
        def x_ready():
            require(xvfb.poll() is None, "isolated Xvfb exited")
            return run("xwininfo", "-root").returncode == 0
        await_("private Xvfb did not start", x_ready)
        run("xsetroot", "-solid", "#182a1f").check_returncode()
        run("xset", "r", "rate", "250", "35").check_returncode()
        yield env, run, popen
    finally:
        for p in reversed(procs):
            if p.poll() is None:
                with contextlib.suppress(ProcessLookupError):
                    os.killpg(p.pid, signal.SIGTERM)
        for p in procs:
            try: p.wait(timeout=2)
            except sp.TimeoutExpired:
                with contextlib.suppress(ProcessLookupError): os.killpg(p.pid, signal.SIGKILL)
                p.wait()


def desktop_fixtures(env, temp):
    dest = Path(env["XDG_DATA_HOME"])/"applications"
    dest.mkdir()
    attempted = OUT/"MUST-NOT-RUN"
    tools = temp/"bin"
    tools.mkdir(mode=0o700)
    oldpath = env["PATH"]
    env["PATH"] = str(tools)+os.pathsep+oldpath
    guard = tools/"forma-fixture-never-run"
    guard.write_text(f"#!/bin/sh\ntouch {shlex.quote(str(attempted))}\n")
    guard.chmod(0o700)
    for id_, name, text, icon in (
        ("forma-a", "Форма Альфа", "Терминал, заметки", "utilities-terminal"),
        ("forma-b", "Форма Бета", "Редактор, раскладка", "accessories-text-editor"),
        ("forma-c", "Форма Гамма", "Графика, эскизы", "applications-graphics"),
        ("forma-d", "Форма Дельта", "Интернет, документация", "web-browser"),
        ("forma-e", "Коллекция", "Музыка", "multimedia-player"),
        ("forma-f", "Файловый менеджер", "Каталог", "system-file-manager"),
    ):
        (dest/(id_+".desktop")).write_text(
            f"[Desktop Entry]\nType=Application\nName={name}\nName[ru]={name}\n"
            f"Comment={text}\nKeywords=Форма;Проверка;\nExec={guard}\nIcon={icon}\nTerminal=false\n"
        )
    return attempted


def run_test(temp, env, run, popen):
    attempted = desktop_fixtures(env, temp)
    launcher_log = OUT/"launcher.log"
    config = temp/"i3.conf"
    def app_command(*flags):
        return shlex.join([str(args.app), *flags])
    config.write_text(
        "set $mod Mod4\nfont pango:monospace 8\n"
        f'bindsym $mod+space exec --no-startup-id {shlex.join(["env", f"FORMA_LAUNCHER_FIXTURE_DELAY_MS={DELAY_MS}"])} {app_command("--preview")} >> {shlex.quote(str(launcher_log))} 2>&1\n'
    )
    with (OUT/"i3.log").open("w") as log:
        popen("i3", "-c", str(config), stdout=log, stderr=log)
    await_("i3 IPC unavailable", lambda: run("i3-msg", "-t", "get_version").returncode == 0)

    def key(*keys):
        run("xdotool", "key", "--clearmodifiers", *keys).check_returncode()

    def access():
        query = run("xdotool", "search", "--onlyvisible", "--name", r"Forma M3.*приложения")
        return query.stdout.splitlines()[0] if query.returncode == 0 and query.stdout.strip() else None

    def snapshot(name, xid):
        run("maim", "--hidecursor", "--window", xid, str(OUT/(name+".png"))).check_returncode()
        require((OUT/(name+".png")).stat().st_size>1000, "missing or empty PNG "+name)

    def read_states():
        try: lines=launcher_log.read_text().splitlines()
        except FileNotFoundError: return []
        return [json.loads(m.group(1)) for line in lines
                if (m:=re.search(r"forma-(?:launcher-)?state:\s*(\{.*\})", line))]
    def state(name="state"):
        count=len(read_states())
        key("F8")
        return await_(name, lambda: (x[-1] if len(x:=read_states())>count else None), timeout=.8)
    def await_state(check, name):
        return await_(name, lambda: (x if check(x:=state(name)) else None))

    def paste(text):
        if not text:
            t=monotonic_ms()
            key("ctrl+a","BackSpace")
            return t
        p=popen("xclip", "-selection", "clipboard", "-in", "-quiet",
                stdin=sp.PIPE, stdout=sp.DEVNULL, stderr=sp.DEVNULL)
        p.stdin.write(text.encode())
        p.stdin.close()
        await_("isolated clipboard not ready",lambda: p.poll() is None and
               run("xclip","-selection","clipboard","-out").stdout==text,timeout=1)
        t=monotonic_ms()
        key("ctrl+a","ctrl+v")
        return t

    results = {"deliberate_index_delay_ms":DELAY_MS, "cases": {}, "frames": {}}
    t0=monotonic_ms()
    key("Super_L+space")
    xid=await_("launcher did not map from i3 shortcut", access)
    results["hotkey_to_map_observed_ms"]=round(monotonic_ms()-t0,1)
    snapshot("hotkey-first",xid)
    results["hotkey_to_first_png_upper_bound_ms"]=round(monotonic_ms()-t0,1)
    early=state("initial early state")
    require(not early["ready"],early)
    require(early["focus"]=="search",early)
    require(results["hotkey_to_first_png_upper_bound_ms"]<DELAY_MS,results)
    results["cases"]["hotkey_and_first_paint_during_index"]=early

    paste(START)
    key("Return")
    early_query=state("Unicode query while indexing")
    require(early_query["query"]==START and not early_query["ready"] and not early_query["mock"],early_query)
    ready = await_state(lambda x: x["ready"],"index not ready")
    results["hotkey_to_index_ready_observed_ms"]=round(monotonic_ms()-t0,1)
    require(ready["query"]==START and ready["count"]==1 and ready["selected"]=="terminal",ready)
    results["cases"]["cyrillic_before_index_and_ready"]=ready
    snapshot("cyrillic-results",xid)

    paste("Бра")
    paste("съемка")
    latest = await_state(lambda x: x["query"]=="съемка" and x["count"]==1 and x.get("pending") is not True,"latest query not reflected")
    require(latest["selected"]=="images",latest)
    results["cases"]["latest_query"]=latest
    paste("точно нет совпадений 90909")
    none=await_state(lambda x: x["query"].startswith("точно нет") and x["count"]==0 and x.get("pending") is not True,"no matches state unavailable")
    results["cases"]["no_results"]=none
    snapshot("no-matches",xid)
    paste("")
    recovery=await_state(lambda x: x["query"]=="" and x["count"]==10,"stale empty results")
    results["cases"]["recovery"]=recovery

    arrow_states=[]
    for keyname in ("Down","Right","Down","Left","Up"):
        key(keyname)
        arrow_states.append(state("arrow "+keyname))
    ids = [x["selected"] for x in arrow_states]
    require(all(ids) and len(set(ids))==4 and ids[0]==ids[4],ids)
    snapshot("contour",xid)
    key("Escape")
    require(state("escape restores search")["focus"]=="search","Escape did not restore search")
    results["cases"]["arrows_and_back_to_search"]=arrow_states

    timings = {"search_observed_ms":[], "arrow_observed_ms":[]}
    for i in range(12):
        text = ("ТЕРМИНАЛ","Браузер")[i%2]
        t0_query=paste(text)
        one=await_state(lambda x: x["query"]==text and x["count"]==1 and x.get("pending") is not True and x["selected"]==("terminal","browser")[i%2],"timed search state")
        timings["search_observed_ms"].append(round(monotonic_ms()-t0_query,2))
    paste("")
    await_state(lambda x: x["query"]=="" and x["count"]==10,"restore timing input")
    key("Down")
    previous=state("first timing focus")["selected"]
    for i in range(12):
        t0_arrow=monotonic_ms()
        key(("Right","Left")[i%2])
        arrow=await_state(lambda x: x["selected"] and x["selected"]!=previous,"timed arrow state")
        timings["arrow_observed_ms"].append(round(monotonic_ms()-t0_arrow,2))
        previous=arrow["selected"]
    key("Escape")
    require(state("restore search after timings")["focus"]=="search","timed arrow recovery")
    results["timings"]={k:{"samples_ms":v,"median_ms":round(statistics.median(v),2)} for k,v in timings.items()}
    key("Down")
    selection=state("intentional keyboard selection")
    require(selection["focus"]=="grid",selection)
    run("xdotool","keydown","--clearmodifiers","Return").check_returncode()
    try:
        time.sleep(.8)
    finally:
        run("xdotool","keyup","--clearmodifiers","Return").check_returncode()
    marked=await_state(lambda x: x.get("mock"),"mock activation marker missing")
    require(marked["mock"]==selection["selected"],marked)
    require(not attempted.exists(),"a fixture application executed")
    require(launcher_log.read_text().count("forma-launcher-mock:")==1,"held Enter must produce exactly one no-op activation marker")
    results["cases"]["mock_only_acknowledgement"]=marked
    snapshot("mock-acknowledgement",xid)
    key("Escape", "Escape")
    await_("launcher did not close",lambda: not access())

    # Deliberately hold worker search while a known previously valid result remains.
    original_log=launcher_log
    launcher_log=OUT/"stale-enter.log"
    env["FORMA_LAUNCHER_QUERY_DELAY_MS"]="300"
    with launcher_log.open("w") as log:
        popen(str(args.app),"--preview",stdout=log,stderr=log)
    xid=await_("stale-result launcher setup",access)
    run("xdotool","windowactivate","--sync",xid).check_returncode()
    paste("ТЕРМИНАЛ")
    selected=await_state(lambda x: x["query"]=="ТЕРМИНАЛ" and x["count"]==1 and x.get("pending") is not True,"stale setup result")
    require(selected["selected"]=="terminal",selected)
    key("z", "Return")
    pending=state("Enter while a replacement query is pending")
    require(pending["query"]=="ТЕРМИНАЛz" and pending["count"]==1 and pending["pending"] and not pending["mock"],pending)
    after=await_state(lambda x: x["count"]==0 and not x["pending"],"pending filter resolves to empty")
    require(not after["mock"] and "forma-launcher-mock:" not in launcher_log.read_text(),after)
    results["cases"]["stale_enter_blocked"]=pending
    key("Escape","Escape")
    await_("stale-test launcher did not close",lambda: not access())
    env.pop("FORMA_LAUNCHER_QUERY_DELAY_MS")
    launcher_log=original_log

    # Audit render-only snapshots in the same private X11 server; do not time the connection.
    for direction in DIRECTIONS:
        for ms in FRAME_TIMES:
            prefix=f"{direction}-{ms:03}"
            png=OUT/(prefix+".png")
            completed=run(str(args.app),"--frame",str(ms),"--direction",direction,"--output",str(png))
            require(completed.returncode==0,completed.stderr)
            frame_json=next((x for x in completed.stderr.splitlines() if x.startswith("{")),None)
            require(frame_json and png.stat().st_size>1000,f"no evidence for {prefix}: {completed.stderr}")
            results["frames"][prefix]=json.loads(frame_json)
            (OUT/(prefix+".json")).write_text(frame_json+"\n")
    reduced_png=OUT/"reduced.png"
    reduced=run(str(args.app),"--reduced","--frame","67","--direction","right","--output",str(reduced_png))
    require(reduced.returncode==0 and reduced_png.stat().st_size>1000,reduced.stderr)
    results["cases"]["reduced_frame"]=json.loads(next(x for x in reduced.stderr.splitlines() if x.startswith("{")))
    require(results["cases"]["reduced_frame"]["reduced"] and results["cases"]["reduced_frame"]["impulse"]==0, reduced.stderr)
    endings=[results["frames"][f"{d}-220"] for d in DIRECTIONS]
    baseline=endings[0]["radii"][0]
    require(all(p["impulse"]==0 and all(abs(r-baseline)<.001 for r in p["radii"]) for p in endings),
            "rest pose is not an even, stationary contour")
    for ms in FRAME_TIMES:
        poses=[results["frames"][f"{d}-{ms:03}"] for d in DIRECTIONS]
        energies=[sum(abs(r-baseline) for r in p["radii"]) for p in poses]
        # All cardinal axes have identical L1 radius perturbation. Diagonal peak
        # radius matches (direction is normalized, hence only two corners flex).
        require(max(energies[:4])-min(energies[:4])<.001, "cardinal asymmetry "+repr(energies))
        spans=[max(abs(r-baseline) for r in p["radii"]) for p in poses]
        require(max(spans)-min(spans)<.001, "diagonal amplitude mismatch "+repr(spans))
        focus=[p["focusRect"] for p in poses]
        require(all(p["focus"]=="grid" and r and 0<r["iconX"]<r["labelX"]<r["w"] for p,r in zip(poses,focus)),focus)
        for p0,r in zip(poses,focus):
            a,b,c,d=p0["radii"]
            require(max(a+d,b+c)<=r["h"]-3+.001 and max(a+b,c+d)<=r["w"]-3+.001,
                    f"contour self-intersection at {p0['direction']} {ms}: {p0['radii']}/{r}")
            require(not r["clip"] and 0<=r["iconX"]<r["iconRight"]<=r["labelX"]<r["labelRight"]<=r["w"],
                    f"contour does not contain one complete icon/label: {r}")
        if ms==0: require(min(spans)>0,"first frame does not respond")
        if ms==220: require(max(spans)==0,"shape did not settle")
    for w in (390,920):
        png=OUT/f"layout-{w}.png"
        c=run(str(args.app),"--width",str(w),"--frame","56","--direction","right","--output",str(png))
        require(c.returncode==0 and png.stat().st_size>1000,c.stderr)
        pose=json.loads(next(x for x in c.stderr.splitlines() if x.startswith("{")))
        r=pose["focusRect"]
        require(pose["width"]==w and pose["cols"]==(2 if w==390 else 3),pose)
        require(not r["clip"] and 0<=r["iconX"]<r["iconRight"]<=r["labelX"]<r["labelRight"]<=r["w"],pose)
        results["cases"][f"layout_{w}"]=pose
    require(not attempted.exists(),"a fixture application executed")
    return results

if __name__=="__main__":
    for bin_ in ("Xvfb","xset","xwininfo","xdotool","xauth","xsetroot","i3","i3-msg","maim","xclip"):
        require(shutil.which(bin_),f"missing dependency {bin_}")
    with tempfile.TemporaryDirectory(prefix="forma-launcher-qa-") as path:
        temp=Path(path)
        with laboratory(temp) as session:
            results=run_test(temp,*session)
    (OUT/"results.json").write_text(json.dumps(results,ensure_ascii=False,indent=2)+"\n")
    print(json.dumps({"status":"PASS","frames":len(results["frames"]),"hotkey_to_map_observed_ms":results["hotkey_to_map_observed_ms"],"hotkey_to_first_png_upper_bound_ms":results["hotkey_to_first_png_upper_bound_ms"],"hotkey_to_index_ready_observed_ms":results["hotkey_to_index_ready_observed_ms"],"timing_median_ms":{k:x["median_ms"] for k,x in results["timings"].items()}},ensure_ascii=False))
