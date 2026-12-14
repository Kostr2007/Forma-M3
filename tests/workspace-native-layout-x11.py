#!/usr/bin/env python3
"""Exercise the packaged Forma LayoutController against an isolated real i3."""

import argparse
import contextlib
import json
import os
from pathlib import Path
import select
import subprocess
import tempfile
import time


CONFIG = """# i3 config file (v4)
font pango:monospace 10
gaps inner 14
default_border pixel 0
workspace_layout default
"""

QML = """
import QtQuick

Item {
    id: harness
    property string scenario: __SCENARIO__
    property string mode: __MODE__
    property string commitSignal: ""
    property string previewWindow: ""
    property int step: 0

    function tick() {
        if (layoutController.busy || step === 0)
            return
        if (step === 1 && scenario !== "inspect") {
            step = 2
            layoutController.preview(mode)
            if (layoutController.selected !== mode) {
                done()
                return
            }
            if (scenario === "stale") {
                previewWindow = bridge.activeWindowId
                console.warn("FORMA_LAYOUT_PREVIEW_READY")
                return
            }
            layoutController.apply()
            if (scenario === "cancel")
                layoutController.cancel()
            return
        }
        if (scenario === "stale" && step === 2)
            return
        done()
    }

    function done() {
        step = 0
        console.warn("FORMA_LAYOUT_RESULT " + JSON.stringify({
            options: layoutController.options, applied: layoutController.applied,
            selected: layoutController.selected, feedback: layoutController.feedback,
            committed: commitSignal
        }))
        Qt.quit()
    }

    Connections {
        target: bridge
        function onBootstrapReady() {
            harness.step = 1
            layoutController.inspect()
        }
        function onChanged() {
            if (harness.scenario !== "stale" || harness.step !== 2 ||
                !harness.previewWindow || bridge.activeWindowId === harness.previewWindow)
                return
            harness.step = 3
            layoutController.apply()
        }
    }

    Connections {
        target: layoutController
        function onChanged() { Qt.callLater(harness.tick) }
        function onCommitted(mode) { harness.commitSignal = mode }
    }
}
"""


def wait_for(get, label):
    deadline = time.monotonic() + 5
    while time.monotonic() < deadline:
        with contextlib.suppress(subprocess.CalledProcessError):
            result = get()
            if result:
                return result
        time.sleep(0.025)
    raise RuntimeError(f"Timed out: {label}")


def descendants(node):
    yield node
    for child in node["nodes"] + node["floating_nodes"]:
        yield from descendants(child)


def midpoint(left, right):
    left_rect, right_rect = left["rect"], right["rect"]
    return (left_rect["x"] + left_rect["width"] + right_rect["x"]) / 2


def signature(container):
    return [
        (node["id"], node["layout"], node["rect"], node["percent"], node["fullscreen_mode"])
        for node in descendants(container)
    ]


def stop(process):
    if process.poll() is None:
        process.terminate()
        try:
            process.wait(timeout=2)
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait()


class TestSession:
    def __init__(self, resources, folder, executable):
        self.resources = resources
        self.folder = folder
        self.executable = executable
        self.env = {key: value for key, value in os.environ.items()
                    if key not in {"DISPLAY", "I3SOCK", "SESSION_MANAGER", "XAUTHORITY", "XDG_RUNTIME_DIR"}}
        self.env.update(QT_QPA_PLATFORM="xcb", QT_SCALE_FACTOR="1", QT_FORCE_STDERR_LOGGING="1",
                        FORMA_DISABLE_TRAIL_PERSIST="1")
        read, write = os.pipe()
        try:
            self.launch("Xvfb", "-displayfd", str(write), "-screen", "0", "2000x720x24",
                        "-nolisten", "tcp", "-noreset", "-ac", pass_fds=(write,))
        finally:
            os.close(write)
        try:
            if not select.select([read], [], [], 5)[0]:
                raise RuntimeError("Xvfb did not allocate an isolated display")
            number = os.read(read, 16).decode().strip()
        finally:
            os.close(read)
        assert number.isdecimal() and f":{number}" != os.environ.get("DISPLAY"), number
        self.env["DISPLAY"] = f":{number}"
        self.socket = folder / "test-i3.sock"
        config = folder / "i3.conf"
        config.write_text(CONFIG + f"ipc-socket {self.socket}\n", encoding="utf-8")
        self.launch("i3", "-c", str(config), "--fake-outputs",
                    "1000x720+0+0,1000x720+1000+0", env=self.env)
        wait_for(lambda: self.socket.exists() and self.ipc("get_outputs"), "isolated i3")
        self.env["I3SOCK"] = str(self.socket)

    def launch(self, *args, **kwargs):
        process = subprocess.Popen(args, stdout=subprocess.DEVNULL,
                                   stderr=subprocess.DEVNULL, **kwargs)
        self.resources.callback(stop, process)
        return process

    def ipc(self, kind, *args):
        return json.loads(subprocess.check_output(
            ["i3-msg", "-s", str(self.socket), "-t", kind, *args],
            env=self.env, stderr=subprocess.DEVNULL, timeout=2
        ))

    def command(self, command):
        result = self.ipc("command", command)
        assert all(reply["success"] for reply in result), result

    def tree(self):
        return list(descendants(self.ipc("get_tree")))

    def find(self, container_id):
        return next(node for node in self.tree() if node["id"] == container_id)

    def create_window(self, suffix):
        title = f"Forma layout synthetic {suffix}"
        self.launch("xterm", "-T", title, "-e", "sleep", "180", env=self.env)
        return wait_for(lambda: next((node for node in self.tree() if node["name"] == title and
                                     node["window"] is not None), None), title)

    def native(self, scenario, mode="", on_preview=None, disconnect=False):
        fixture = self.folder / "Layout.qml"
        fixture.write_text(QML.replace("__SCENARIO__", json.dumps(scenario)).replace(
            "__MODE__", json.dumps(mode)), encoding="utf-8")
        env = self.env.copy()
        if disconnect:
            env["I3SOCK"] = str(self.folder / "absent.sock")
        process = subprocess.Popen(
            [self.executable, "--standalone", "--components", "layouts", "--qml", str(fixture)],
            env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT
        )
        output = bytearray()
        sent = False
        deadline = time.monotonic() + 10
        try:
            while time.monotonic() < deadline:
                if not select.select([process.stdout], [], [], 0.1)[0]:
                    continue
                chunk = os.read(process.stdout.fileno(), 4096)
                if not chunk:
                    break
                output.extend(chunk)
                if on_preview and not sent and b"FORMA_LAYOUT_PREVIEW_READY" in output:
                    on_preview()
                    sent = True
            returncode = process.wait(timeout=1)
        finally:
            stop(process)
        stdout = output.decode(errors="replace")
        assert returncode == 0, stdout
        assert not on_preview or sent, stdout
        for line in stdout.splitlines():
            if "FORMA_LAYOUT_RESULT " in line:
                return json.loads(line.split("FORMA_LAYOUT_RESULT ", 1)[1])
        raise AssertionError(stdout)


def verify(session):
    a = session.create_window("A")
    b = session.create_window("B")
    workspace = next(node for node in session.tree() if node["type"] == "workspace" and
                     {child["id"] for child in node["nodes"]} == {a["id"], b["id"]})
    workspace_id = workspace["id"]
    result = session.native("commit", "main")
    assert result["committed"] == result["applied"] == "main", result

    workspace = session.find(workspace_id)
    left, right = workspace["nodes"]
    expected = workspace["rect"]["x"] + workspace["rect"]["width"] * .65
    measured = midpoint(left, right)
    assert abs(measured - expected) <= 1, (measured, expected)
    frozen = signature(workspace)

    result = session.native("cancel", "split")
    assert result["applied"] == "main" and not result["committed"] and not result["selected"], result
    assert signature(session.find(workspace_id)) == frozen

    result = session.native("stale", "split", on_preview=lambda: session.command(f'[con_id={left["id"]}] focus'))
    assert result["applied"] == "main" and not result["committed"] and result["feedback"], result
    assert signature(session.find(workspace_id)) == frozen

    session.command(f'[con_id={right["id"]}] focus, split v')
    c = session.create_window("C")
    workspace = session.find(workspace_id)
    branch = workspace["nodes"][1]
    vertical = [(node["id"], node["rect"]["height"]) for node in branch["nodes"]]
    assert branch["layout"] == "splitv" and len(vertical) == 2, branch["layout"]

    result = session.native("commit", "split")
    assert result["committed"] == result["applied"] == "split", result
    workspace = session.find(workspace_id)
    left, branch = workspace["nodes"]
    assert vertical == [(node["id"], node["rect"]["height"]) for node in branch["nodes"]]
    expected_nested = workspace["rect"]["x"] + workspace["rect"]["width"] * .5
    nested_measurements = [midpoint(left, node) for node in branch["nodes"]]
    assert all(abs(border - expected_nested) <= 1 for border in nested_measurements), nested_measurements

    before_fullscreen = signature(workspace)
    result = session.native("commit", "single")
    assert result["committed"] == result["applied"] == "single", result
    assert session.find(c["id"])["fullscreen_mode"] == 1
    result = session.native("commit", "restore")
    assert result["committed"] == "restore" and result["applied"] == "split", result
    assert signature(session.find(workspace_id)) == before_fullscreen

    session.command(f'[con_id={c["id"]}] floating enable')
    floating = session.find(workspace_id)["floating_nodes"]
    assert len(floating) == 1 and floating[0]["nodes"][0]["id"] == c["id"]
    result = session.native("inspect")
    assert not result["options"]["main"]["enabled"] and not result["options"]["single"]["enabled"], result

    original = next(row["output"] for row in session.ipc("get_workspaces") if row["focused"])
    other = next(row["name"] for row in session.ipc("get_outputs") if row["name"] != original)
    session.command(f"focus output {other}")
    session.create_window("D")
    result = session.native("inspect")
    assert not result["options"]["main"]["enabled"] and result["options"]["single"]["enabled"], result

    result = session.native("inspect", disconnect=True)
    assert not any(option["enabled"] for option in result["options"].values()) and result["feedback"], result
    print(json.dumps({"flat_65_35_seam_x": measured, "nested_50_50_seams_x": nested_measurements,
                      "cancel": "ok", "stale_target": "ok", "fullscreen_and_restore": "ok",
                      "floating": "blocked", "different_output": "blocked", "i3_ipc_missing": "blocked"}))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("executable", type=lambda path: Path(path).resolve())
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="forma-layout-x11-") as directory, contextlib.ExitStack() as cleanup:
        verify(TestSession(cleanup, Path(directory), args.executable))


if __name__ == "__main__":
    main()
