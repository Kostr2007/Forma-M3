from lab import app, opts, out, qa, wait, pause, width, reduced, frame, setup, dark
from pathlib import Path
import json, shutil, sys, time, shlex, re

before = "before" in sys.argv
with qa["fixture"](opts, out) as t:
    setup(t)
    programs = t.root / "fixture-bin"
    cfg = Path(t.env["XDG_CONFIG_HOME"]) / "eww"
    assert str(cfg).startswith(str(t.root))
    # Resolve only the installed styles and Yuck sources. All providers run in the fixture.
    for path in (Path.home() / ".config/eww").iterdir():
        if path.suffix in (".yuck", ".scss"):
            shutil.copyfile(path, cfg / path.name)
    (cfg / "vars.yuck").write_text(
        re.sub(
            r"^\(defpoll user_name .*$",
            r'(defvar user_name "Кира")',
            (cfg / "vars.yuck").read_text(),
            flags=re.M,
        )
    )
    for name in ["m3-screenshot", "m3-wallpicker", "m3-lock", "systemctl"]:
        (programs / name).symlink_to("fixture-command")
    exe = programs / "fixture-command"
    helper = exe.read_text().replace(
        "'notif-history':[]",
        """'toggles':{'bt':False,'bt_present':False,'night':True,'autotiling':True,'micmuted':True,'dark':True},
            'sys':{'gpu':18,'gpu_temp':44,'uptime':'2 ч 14 мин'},
            'media-pos':31,
            'notif-history':[{'app':'Календарь','summary':'Проверка очень длинной русской подписи центра управления','id':27,'body':'Обсуждение макета в 15:00','urgent':False,'ago':'2 мин'}]""",
    )
    helper = helper.replace(
        "elif name=='m3-eww':",
        """elif name=='m3-theme' and args==['state']:
    print(json.dumps(dict(scheme='tonal-spot',scheme_name='Тональная',mode='dark',thumb='')))
elif name=='m3-eww':""",
    ).replace("Тестовые колонки", "Студийные колонки с дополнительным аудиовыходом")
    helper = helper.replace("'dark':True", "'dark':" + str(dark)).replace(
        "mode='dark'", "mode='" + ("dark" if dark else "light") + "'"
    )
    exe.write_text(helper)
    # m3-popup and Forma's --show may both be present. Keep the original fallback addressable.
    (programs / "m3-popup").unlink()
    original = Path(shutil.which("m3-popup")).resolve()
    t.env.update(FORMA_EWW_POPUP=str(original), FORMA_USER_INITIAL="К")
    (programs / "m3-popup").symlink_to(
        original
        if before
        else (app.parents[1] / "libexec/forma/m3-popup").resolve(strict=True)
    )
    address = "unix:path=" + str(t.root / "dbus")
    t.spawn("dbus.log", "dbus-daemon", "--session", "--nofork", "--address=" + address)
    wait(lambda: (t.root / "dbus").is_socket(), "private bus")
    t.env["DBUS_SESSION_BUS_ADDRESS"] = address
    if dark:
        dest = Path(t.env["XDG_CACHE_HOME"]) / "m3"
        dest.mkdir(exist_ok=True)
        palette = {
            k.replace("-", "_"): v
            for k, v in re.findall(
                r"^\$([\w-]+): (#[a-fA-F0-9]{6});",
                (cfg / "theme.scss").read_text(),
                re.M,
            )
        }
        (dest / "colors.json").write_text(
            json.dumps({"colors": dict(palette, mode="dark")})
        )
    state = Path(t.env["HOME"]) / ".local/state/forma-native/desktop-release"
    state.mkdir(parents=True)
    (state / "status-package").symlink_to(app.parents[1])
    path = state / "forma-route"
    shutil.copyfile(Path("tools/forma-i3-route"), path)
    path.chmod(0o700)
    assert (
        path.read_bytes()
        == (
            Path.home() / ".local/state/forma-native/desktop-release/forma-route"
        ).read_bytes()
    )
    # i3 was launched by the fixture before the stub PATH and private bus were set.
    wrapper = programs / "shortcut"
    wrapper.write_text(
        "#!/usr/bin/env bash\n"
        + "".join(
            "export " + k + "=" + shlex.quote(t.env[k]) + "\n"
            for k in (
                "PATH",
                "DBUS_SESSION_BUS_ADDRESS",
                "FORMA_LAB_ROOT",
                "FORMA_LAB_EWW",
                "FORMA_EWW_POPUP",
            )
        )
        + 'exec "$HOME/.local/state/forma-native/desktop-release/forma-route" controls\n'
    )
    wrapper.chmod(0o700)
    with (t.root / "i3.conf").open("a") as f:
        f.write("bindsym Mod4+n exec --no-startup-id " + str(wrapper) + "\n")
    t.command("reload")
    t.spawn("eww.log", "eww", "--no-daemonize", "daemon")
    wait(lambda: t.run("eww", "ping", check=False).returncode == 0, "private eww")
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
    key = t.capture.send_keys
    click = t.capture.click

    def old():
        return t.search("--name", "^Eww - control-center$")

    def snap(label, delay=0.42):
        pause(delay)
        im = frame(t)
        im.save(out / (label + "-all.png"))
        im.crop((max(0, width - 560), 0, width, 790)).save(out / (label + ".png"))
        print(label, t.input_focus() == panel, old(), flush=True)

    pause(0.55)
    times = {}

    def series(name, action, duration=0.48):
        start = time.monotonic
        box = (max(0, width - 560), 0, min(width, 560), 742)
        seq = [(-1, frame(t, box))]
        begin = start()
        action()
        while start() - begin < duration:
            if name == "reverse" and start() - begin > 0.065 and not times.get("left"):
                times["left"] = round((start() - begin) * 1000)
                key("Left")
            img = frame(t, box)
            seq.append((round((start() - begin) * 1000), img))
            pause(0.011)
        stamps = []
        for j, (at, img) in enumerate(seq):
            img.save(out / f"{name}-{j:02}.png", compress_level=1)
            stamps.append(at)
        times[name] = stamps
        (out / "frames.json").write_text(json.dumps(times))

    if before:
        key("Super_L", "n")
    else:
        series("open", lambda: key("Super_L", "n"))
    wait(lambda: t.input_focus() == panel, "Super+n")
    snap("shortcut")
    assert not old()
    if before:
        click((width - 150, 480))
        snap("all")
        if not old():
            t.run("m3-popup", "control-center")
        wait(old, "original center")
        snap("legacy")
        t.run("m3-popup", "close")
        wait(lambda: not old(), "close original")
        t.run("m3-popup", "control-center")
        wait(old, "direct")
        snap("direct")
        t.run("m3-popup", "close")
    else:
        series("tab", lambda: key("Right"))
        snap("sound")
        key("End")
        snap("history")
        key("Left")
        snap("theme")
        key("Home")
        pause(0.33)

        def reverse():
            key("Right")

        series("reverse", reverse)
        snap("reversed")
        assert not old() and t.input_focus() == panel
        series("exit", lambda: key("Escape"))
        wait(lambda: t.input_focus() == t.ids["editor"], "return")
        t.run("m3-popup", "control-center")
        wait(lambda: t.input_focus() == panel, "direct native")
        snap("direct")
        assert not old()
        if width > 800:
            click((width - 350, 175))
            snap("click-sound")
            click((width - 125, 347))
            pause(0.8)
            click((width - 111, 558))
            pause(0.15)
            click((width - 210, 175))
            snap("click-theme")
            click((width - 295, 327))
            pause(0.3)
            click((width - 290, 581))
            snap("personal")
            key("Escape")
            snap("back")
            assert t.input_focus() == panel
            click((width - 97, 175))
            snap("click-history")
            click((width - 211, 380))
            pause(0.12)
            click((width - 58, 360))
            pause(0.12)
            key("Escape")
            pause(0.35)
            t.run("m3-popup", "control-center")
            pause(0.45)
            click((width - 189, 240))
            pause(0.12)
            t.capture.move((width - 380, 240))
            t.run("xdotool", "click", "3")
            wait(lambda: t.input_focus() == t.ids["editor"], "secondary action")
            pause(0.29)
            t.run("m3-popup", "control-center")
            pause(0.4)
        t.run("m3-popup", "close")
        wait(lambda: t.input_focus() == t.ids["editor"], "dismiss")
        pause(0.38)
        if width > 800:
            click((width - 84, 30))
            snap("quick")
            click((width - 150, 480))
            snap("all")
            assert t.input_focus() == panel and not old()
            key("Escape")
            pause(0.35)
        key("Super_L", "n")
        wait(lambda: t.input_focus() == panel, "early open")
        pause(0.043)
        key("Escape")
        snap("cancel")
        assert t.input_focus() == t.ids["editor"] and not old()
        t.run(str(app), "--quit")
        wait(lambda: not t.search("--name", "^Forma · Панель i3$"), "stopped")
        t.run("m3-popup", "control-center")
        wait(old, "fallback to original")
        snap("fallback")
        t.run("m3-popup", "close")
        wait(lambda: not old(), "fallback close")
        key("Super_L", "n")
        wait(old, "i3 fallback")
        t.run("m3-popup", "close")
        wait(lambda: not old(), "i3 fallback close")
        if width > 800:
            actions = (t.root / "actions.log").read_text()
            for expected in [
                "@DEFAULT_AUDIO_SOURCE@",
                "playerctl play-pause",
                "m3-theme scheme vibrant",
                "dunstctl history-pop 27",
                "dunstctl history-rm 27",
                "m3-settings --page network",
            ]:
                assert expected in actions, (actions, expected)
            assert "m3-toggle bt" not in actions
        if (t.root / "actions.log").is_file():
            shutil.copyfile(t.root / "actions.log", out / "actions.log")
    t.run("eww", "kill", check=False)
