"""Read the cursor actually selected by X, including its hotspot, and identify its binary."""

import hashlib
import json
import shlex
import struct
import sys
from pathlib import Path

from lab import app, frame, opts, out, pause, qa, setup, wait
from PIL import Image

base = Path(__file__).resolve().parent
icons = Path(sys.argv[5]).resolve()
theme = sys.argv[6]
rofi = Path(sys.argv[7]).resolve(strict=True)
roles = ["default", "pointer", "text", "ew-resize", "wait"]
report = []


def signature(w, h, x, y, raw):
    return hashlib.sha256(struct.pack("<4I", w, h, x, y) + raw).hexdigest()


def files(size):
    index = {}
    for f in (icons / theme / "cursors").iterdir():
        if f.is_symlink():
            continue
        data = f.read_bytes()
        if data[:4] != b"Xcur":
            continue
        _, offset, _, n = struct.unpack_from("<4sIII", data)
        for i in range(n):
            kind, s, k = struct.unpack_from("<3I", data, offset + i * 12)
            if kind != 0xFFFD0002 or s != size:
                continue
            hdr, _, _, _, w, h, x, y, _ = struct.unpack_from("<9I", data, k)
            index[signature(w, h, x, y, data[k + hdr : k + hdr + w * h * 4])] = f.name
    return index


with qa["fixture"](opts, out) as t:
    setup(t)
    gtk = Path(t.env["XDG_CONFIG_HOME"]) / "gtk-3.0"
    gtk.mkdir(exist_ok=True)
    t.env.update(
        GDK_BACKEND="x11",
        XCURSOR_PATH=str(icons) + ":/run/current-system/sw/share/icons",
        NO_AT_BRIDGE="1",
    )
    for size in [24, 32]:
        index = files(size)
        t.run("xrdb", "-merge", input=f"Xcursor.theme: {theme}\nXcursor.size: {size}\n")
        t.env.update(XCURSOR_THEME=theme, XCURSOR_SIZE=str(size))
        (gtk / "settings.ini").write_text(
            f"[Settings]\ngtk-cursor-theme-name={theme}\ngtk-cursor-theme-size={size}\n"
        )

        def read(tool, role, point, background, size=size, index=index):
            t.capture.move(point)
            pause(0.075)
            c = t.capture.fixes.XFixesGetCursorImage(t.capture.d)
            try:
                v = c.contents
                w, h, x, y = v.width, v.height, v.xhot, v.yhot
                raw = b"".join(
                    struct.pack("<I", v.pixels[i] & 0xFFFFFFFF) for i in range(w * h)
                )
                digest = signature(w, h, x, y, raw)
                report.append(
                    {
                        "tool": tool,
                        "size": size,
                        "requested": role,
                        "background": background,
                        "actual": index.get(digest, "unknown"),
                        "pixels": [w, h],
                        "hot": [x, y],
                        "hash": digest,
                    }
                )
            finally:
                t.capture.x.XFree(c)
            return frame(t, pointer=True)

        for tool, cmd in [
            ("Qt", [str(app), "--qml", str(base / "Probe.qml")]),
            ("Gtk", [sys.executable, str(base / "gtk_probe.py")]),
        ]:
            title = "Forma" + tool + "Probe"
            proc = t.spawn(tool + ".log", *cmd)
            xid = wait(lambda title=title: t.search("--name", title), title)
            t.command(
                f"[id={xid}] floating enable, resize set 810 220, move position center"
            )
            pause(0.32)
            x, y, w, h = t.capture.geometry(xid)
            sheet = Image.new("RGB", (800, 200))
            for i, role in enumerate(roles * 2):
                u = i % 5 * 160
                v = i // 5 * 100
                im = read(
                    tool, role, (x + u + 86, y + v + 50), "dark" if v else "light"
                )
                if not i:
                    im.save(out / f"{tool}-{size}-full.png")
                sheet.paste(im.crop((x + u, y + v, x + u + 160, y + v + 100)), (u, v))
            sheet.save(out / f"{tool}-{size}.png")
            if tool == "Qt":
                for i in (0, 1, 2, 3, 4):
                    t.capture.click((x + 160 * i + 86, y + 50))
                    wait(
                        lambda i=i: t.search("--name", f"FormaQtProbe-{i}-86-50$"),
                        "exact click",
                    )
            proc.terminate()
            proc.wait(timeout=3)
        for bg in ["light", "dark"]:
            a, b = ("#faf7f2", "#242329") if bg == "light" else ("#242329", "#faf7f2")
            style = f"* {{ background-color: {a}; text-color: {b}; }} window {{ width: 520px; }} listview {{ lines: 3; }} element {{ padding: 8px; }} element normal.normal, element alternate.normal, element selected.normal, entry, prompt, element-text {{ background-color: {a}; text-color: {b}; }}"
            proc = t.spawn(
                "rofi.log",
                "bash",
                "-c",
                "printf 'Текст\\nФайлы\\nТерминал\\n' | "
                + shlex.join(
                    [
                        str(rofi),
                        "-no-config",
                        "-dmenu",
                        "-p",
                        "Поиск",
                        "-theme-str",
                        style,
                    ]
                ),
            )
            xid = wait(lambda: t.search("--class", "Rofi"), "Rofi")
            pause(0.32)
            x, y, w, h = t.capture.geometry(xid)
            for role, dx, dy in [
                ("entry", 120, 14),
                ("element", 96, h // 2),
                ("edge", w - 38, 15),
            ]:
                im = read("Rofi", role, (x + dx, y + dy), bg)
                im.crop((x, y, x + w, y + h)).save(out / f"rofi-{size}-{bg}-{role}.png")
            t.capture.send_keys("Escape")
            proc.wait(timeout=3)
        print(
            size,
            [
                (i["tool"], i["requested"], i["actual"], i["hot"])
                for i in report
                if i["size"] == size and i["background"] == "light"
            ],
            flush=True,
        )
    (out / "actual.json").write_text(json.dumps(report, indent=2))
    if theme == "Forma":
        assert all(
            i["actual"] == i["requested"] and i["pixels"] == [i["size"]] * 2
            for i in report
            if i["tool"] != "Rofi"
        )
        assert all(
            i["actual"]
            == {"entry": "text", "element": "pointer", "edge": "default"}[
                i["requested"]
            ]
            for i in report
            if i["tool"] == "Rofi"
        )
