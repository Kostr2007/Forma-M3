#!/usr/bin/env python3
"""Exercise the packaged Forma catalog, preferences and simulated power in an isolated X session."""

import argparse
import json
import os
from pathlib import Path
import select
import shlex
import shutil
import subprocess
import tempfile
import struct
import wave
import time


QML = """
import QtQuick

Item {
    id: harness
    property string phase: __PHASE__
    property int step: 0
    property int oldRevision: 0
    property var signals: []
    property var report: ({})

    function preferences() {
        return { dark: desktop.dark, reduced: desktop.reduced, sound: desktop.sound,
                 volume: desktop.volume, tone: desktop.tone }
    }

    function finish() {
        report.preferences = preferences()
        console.warn("FORMA_DESKTOP_RESULT " + JSON.stringify(report))
        Qt.quit()
    }

    function advance() {
        if (phase !== "exercise" || desktop.pending)
            return
        if (step === 1) {
            step = 2
            report.initial = desktop.results.map(row => ({ id: row.id, name: row.name }))
            oldRevision = desktop.revision
            desktop.search("amber")
            desktop.search("missing")
            desktop.search("iris")
            report.pendingRejected = !desktop.launch("qa.iris.desktop", desktop.revision)
            return
        }
        if (step !== 2)
            return
        step = 3
        report.latest = desktop.results.map(row => ({ id: row.id, name: row.name }))
        report.latestUniqueClass = desktop.results[0]?.uniqueClass
        report.oldRejected = !desktop.launch("qa.iris.desktop", oldRevision)
        report.wrongIdRejected = !desktop.launch("qa.amber.desktop", desktop.revision)
        report.launchAccepted = desktop.launch("qa.iris.desktop", desktop.revision)

        report.simulated = desktop.simulatesPower
        desktop.commitPower("unknown")
        desktop.commitPower("suspend")
        desktop.commitPower("restart")
        desktop.commitPower("off")
        desktop.commitPower("signout")
        report.power = signals

        desktop.setting("dark", true)
        desktop.setting("reduced", true)
        desktop.setting("tone", "iris")
        desktop.setting("volume", 17)
        desktop.setting("tone", "invalid")
        desktop.setting("volume", 101)
        desktop.setting("sound", true)
        complete.start()
    }

    Connections {
        target: desktop
        function onCatalogChanged() { Qt.callLater(harness.advance) }
        function onPowerAccepted(action) { harness.signals.push(action) }
    }
    Timer { id: complete; interval: 400; onTriggered: harness.finish() }

    Component.onCompleted: {
        report.initialPreferences = preferences()
        if (phase === "exercise") {
            step = 1
            desktop.search("formaqa")
        } else {
            Qt.callLater(finish)
        }
    }
}
"""


def wait_for(path):
    until = time.monotonic() + 3
    while time.monotonic() < until:
        if path.is_file() and path.stat().st_size:
            return path.read_text(encoding="utf-8").splitlines()
        time.sleep(0.025)
    raise AssertionError(f"Missing test witness {path.name}")


def write_script(path, content):
    path.write_text(f"#!{shutil.which('bash')}\nset -eu\n{content}\n", encoding="utf-8")
    path.chmod(0o700)


def desktop_file(directory, app_id, name, executable, extra=""):
    (directory / app_id).write_text(
        f"[Desktop Entry]\nType=Application\nName={name}\nExec={executable}\n"
        "Terminal=false\nStartupNotify=false\n" + extra,
        encoding="utf-8"
    )


def configure(folder):
    directories = {key: folder / name for key, name in {
        "HOME": "home", "XDG_DATA_HOME": "data", "XDG_DATA_DIRS": "system-data",
        "XDG_CONFIG_HOME": "config", "XDG_CONFIG_DIRS": "system-config",
        "XDG_CACHE_HOME": "cache", "XDG_STATE_HOME": "state", "XDG_RUNTIME_DIR": "runtime",
    }.items()}
    for path in directories.values():
        path.mkdir(mode=0o700)
    env = {key: value for key, value in os.environ.items()
           if key not in {"DISPLAY", "XAUTHORITY", "SESSION_MANAGER", "XDG_CURRENT_DESKTOP",
                          "XDG_SESSION_ID", "GIO_LAUNCHED_DESKTOP_FILE", "GIO_LAUNCHED_DESKTOP_FILE_PID"}}
    env.update((key, str(value)) for key, value in directories.items())
    env.update(
        QT_QPA_PLATFORM="xcb", QT_SCALE_FACTOR="1", QT_FORCE_STDERR_LOGGING="1",
        FORMA_DISABLE_TRAIL_PERSIST="1", I3SOCK=str(folder / "absent-i3.sock"),
        DBUS_SYSTEM_BUS_ADDRESS=f"unix:path={folder / 'absent-system-bus.sock'}",
        DBUS_SESSION_BUS_ADDRESS=f"unix:path={folder / 'absent-session-bus.sock'}",
        PIPEWIRE_RUNTIME_DIR=str(folder / "runtime"),
        PULSE_SERVER=f"unix:{folder / 'absent-pulse.sock'}",
        GIO_USE_VFS="local"
    )

    fixtures = folder / "bin"
    fixtures.mkdir()
    env["PATH"] = str(fixtures) + os.pathsep + os.defpath
    launch_log = folder / "launch.log"
    audio_log = folder / "audio.log"
    write_script(fixtures / "record-launch",
                 "printf '%s\\n' \"$1\" >> " + shlex.quote(str(launch_log)))
    write_script(fixtures / "pw-play",
                 "printf '%s\\n' \"$@\" >> " + shlex.quote(str(audio_log)) +
                 "\n" + shlex.quote(shutil.which("cat")) + " > " + shlex.quote(str(folder/"contact.raw")))

    local = directories["XDG_DATA_HOME"] / "applications"
    fallback = directories["XDG_DATA_DIRS"] / "applications"
    local.mkdir()
    fallback.mkdir()
    launcher = fixtures / "record-launch"
    desktop_file(local, "qa.amber.desktop", "FormaQA Amber", f"{launcher} amber", "StartupWMClass=FormaQA\n")
    desktop_file(local, "qa.iris.desktop", "FormaQA Iris", f"{launcher} iris", "StartupWMClass=FormaQA\n")
    desktop_file(fallback, "qa.iris.desktop", "FormaQA Iris Fallback", f"{launcher} fallback")
    desktop_file(local, "qa.hidden.desktop", "FormaQA Hidden", f"{launcher} hidden", "Hidden=true\n")
    desktop_file(fallback, "qa.hidden.desktop", "FormaQA Hidden Fallback", f"{launcher} hidden-fallback")
    desktop_file(local, "qa.private.desktop", "FormaQA Private", f"{launcher} private", "NoDisplay=true\n")
    desktop_file(local, "qa.missing.desktop", "FormaQA Missing", f"{launcher} missing",
                 "TryExec=forma-qa-unavailable-command\n")
    return env, launch_log, audio_log


def run_qml(executable, env, fixture, phase):
    fixture.write_text(QML.replace("__PHASE__", json.dumps(phase)), encoding="utf-8")
    result = subprocess.run(
        [executable, "--standalone", "--components", "shelf,quickSettings,power", "--qml", fixture],
        env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=12
    )
    assert result.returncode == 0, result.stdout
    for line in result.stdout.splitlines():
        if "FORMA_DESKTOP_RESULT " in line:
            return json.loads(line.split("FORMA_DESKTOP_RESULT ", 1)[1])
    raise AssertionError(result.stdout)


def verify(executable, folder):
    env, launch_log, audio_log = configure(folder)
    read, write = os.pipe()
    try:
        display = subprocess.Popen(
            ["Xvfb", "-displayfd", str(write), "-screen", "0", "1200x720x24",
             "-nolisten", "tcp", "-noreset", "-ac"],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, pass_fds=(write,)
        )
    finally:
        os.close(write)
    try:
        if not select.select([read], [], [], 5)[0]:
            raise RuntimeError("Xvfb did not allocate an isolated display")
        number = os.read(read, 16).decode().strip()
        assert number.isdecimal() and f":{number}" != os.environ.get("DISPLAY"), number
        env["DISPLAY"] = f":{number}"
        test = run_qml(executable, env, folder / "Desktop.qml", "exercise")
        initial = [{"id": "qa.amber.desktop", "name": "FormaQA Amber"},
                   {"id": "qa.iris.desktop", "name": "FormaQA Iris"}]
        assert test["initial"] == initial and test["latest"] == initial[1:], test
        assert test["latestUniqueClass"] is False, test
        assert test["pendingRejected"] and test["oldRejected"] and test["wrongIdRejected"], test
        assert test["launchAccepted"] and wait_for(launch_log) == ["iris"], test
        assert test["simulated"] and test["power"] == ["suspend", "restart", "off", "signout"], test
        assert test["initialPreferences"] == {
            "dark": False, "reduced": False, "sound": False, "volume": 32, "tone": "system"
        }, test
        prefs = {"dark": True, "reduced": True, "sound": True, "volume": 17, "tone": "iris"}
        assert test["preferences"] == prefs, test
        persisted = run_qml(executable, env, folder / "Desktop.qml", "read")
        assert persisted["preferences"] == prefs, persisted
        args = wait_for(audio_log)
        assert "--raw" in args and "--rate=48000" in args and "--channels=1" in args and args[-1]=="-", args
        # Compare the actual scaled PCM supplied to the mock output.
        with wave.open(str(executable.parent.parent / "share/forma-workspace-panel/contact.wav")) as w:
            frames = w.readframes(w.getnframes())
        expected = b"".join(struct.pack("<h",int(x*17/100)) for (x,) in struct.iter_unpack("<h",frames))
        assert (folder/"contact.raw").read_bytes() == expected and any(expected)
        print(json.dumps({"latest_catalog": [row["id"] for row in test["latest"]],
                          "launch_witness": "iris", "stale_and_wrong_launches": "blocked",
                          "isolated_preferences_persisted": prefs,
                          "mock_audio_volume": 0.17, "simulated_power": test["power"]}))
    finally:
        os.close(read)
        if display.poll() is None:
            display.terminate()
            try:
                display.wait(timeout=2)
            except subprocess.TimeoutExpired:
                display.kill()
                display.wait()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("executable", type=lambda path: Path(path).resolve())
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="forma-desktop-x11-") as directory:
        verify(args.executable, Path(directory))


if __name__ == "__main__":
    main()
