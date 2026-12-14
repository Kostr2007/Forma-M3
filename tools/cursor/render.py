"""Render Forma cursor sources into a fresh icon root using librsvg and Pillow."""

import io
import struct
import subprocess
import sys
from pathlib import Path

from PIL import Image

ink = "#261d2d"
accent = "#ffb8bd"
paper = "#fff8ee"
# Curved left blade, inset seed and a rounded tail on the optical axis.
arrow = "M2.4 2.4 Q2.55 1.8 3.2 2.3 L19 12.2 Q21 13.6 18.4 14.1 L12 14.6 L14.1 19.1 C15.6 22 11.6 23.3 10.3 20.7 L8.25 16 L4.6 19.9 Q2.8 21.3 2.8 18.9 Z"
hand = "M8 12 V4.7 C8 2 11.6 2 11.6 4.7 V8 Q14 6.9 15 9 Q17.7 8.1 18.5 10.5 C21.7 9.7 21 13.6 20.6 16 C20.1 20.4 18.3 21.8 14 21.8 H12 C9.9 21.8 8.8 21.3 7.3 19.5 L3.5 14.6 C1.9 12.2 4.7 10.9 6.2 12.2 L8 13.7Z"
caret = (
    "M8 3 Q11.5 3 11.5 5 Q11.5 3 15 3 M11.5 5 V18 Q11.5 20 8 20 M11.5 18 Q11.5 20 15 20"
)
resize = "M2 12 L6.5 7.6 Q8 6.3 8 8.3 V10.4 H16 V8.3 Q16 6.3 17.5 7.6 L22 12 L17.5 16.4 Q16 17.7 16 15.7 V13.6 H8 V15.7 Q8 17.7 6.5 16.4 Z"
glass = "M6 4 Q6 2.5 8 2.5 H16 Q18 2.5 18 4 C18 8 16 9.3 14 12 C16 14.7 18 16 18 20 Q18 21.5 16 21.5 H8 Q6 21.5 6 20 C6 16 8 14.7 10 12 C8 9.3 6 8 6 4Z"

# Coordinates use a 24 unit design grid. Keep the hit pixel inside the rim.
shapes = {
    "default": (arrow, (2.3, 2.3), "left_ptr arrow top_left_arrow left-arrow"),
    "pointer": (hand, (9.8, 3.1), "hand2 pointing_hand pointing-hand link"),
    "text": (caret, (11.5, 11.5), "xterm ibeam i-beam"),
    "wait": (glass, (12, 12), "watch"),
    "ew-resize": (
        resize,
        (12, 12),
        "sb_h_double_arrow size_hor h_double_arrow col-resize split_h e-resize w-resize left_side right_side",
    ),
    "ns-resize": (
        resize,
        (12, 12),
        "sb_v_double_arrow size_ver v_double_arrow row-resize split_v n-resize s-resize top_side bottom_side",
    ),
    "nwse-resize": (
        resize,
        (12, 12),
        "bd_double_arrow size_fdiag nw-resize se-resize top_left_corner bottom_right_corner",
    ),
    "nesw-resize": (
        resize,
        (12, 12),
        "fd_double_arrow size_bdiag ne-resize sw-resize top_right_corner bottom_left_corner",
    ),
}


def chunk(role, size):
    path, hot, _ = shapes[role]
    angle = {"ns-resize": 90, "nwse-resize": 45, "nesw-resize": -45}.get(role, 0)
    if role == "wait":
        angle = 0
    fill = "none" if role == "text" else ink
    detail = {
        "default": f'<path fill="{accent}" d="M5.2 6.3L15.5 12.4Q8.9 11.7 5.5 15.9Z"/>',
        "text": f'<circle cx="11.5" cy="11.5" r="2" fill="{accent}"/><path stroke="{ink}" stroke-width="1.35" d="{path}"/>',
        "wait": f'<path fill="{accent}" d="M8.3 5 H15.7 Q15.3 7 12 10 Q8.7 7 8.3 5 M8.3 19 Q9 17 12 15 Q15 17 15.7 19 Z"/>',
        "pointer": f'<path stroke="{paper}" stroke-width="0.85" d="M11.6 8 V11 M15 9 V11.4 M18.4 10.4 V12.4"/><path fill="{accent}" d="M10 15Q13 11 16.8 14Q20 17 15.4 19.5Q10 20 10 15Z"/>',
    }.get(role, "")
    if role.endswith("resize"):
        detail = f'<circle cx="12" cy="12" r="1.25" fill="{accent}"/>'
    line = 3.5 if role == "text" else 2.4
    svg = f"""<svg xmlns="http://www.w3.org/2000/svg" width="{size}" height="{size}" viewBox="0 0 24 24">
    <g stroke-linecap="round" stroke-linejoin="round" transform="rotate({angle} 12 12)" fill="{fill}">
    <path d="{path}" stroke="{paper}" stroke-width="{line}" paint-order="stroke fill"/>
    <path d="{path}"/>{detail}</g></svg>"""
    raw = subprocess.check_output(["rsvg-convert"], input=svg.encode())
    img = Image.open(io.BytesIO(raw)).convert("RGBa")
    assert img.size == (size, size)
    x, y = (int(value * size / 24) for value in hot)
    assert img.getpixel((x, y))[3] > 170
    # Xcursor uses little-endian premultiplied ARGB32.
    r, g, b, a = img.split()
    return (
        struct.pack("<9I", 36, 0xFFFD0002, size, 1, size, size, x, y, 0)
        + Image.merge("RGBA", (b, g, r, a)).tobytes()
    )


def build(root):
    theme = root / "Forma"
    dest = theme / "cursors"
    dest.mkdir(parents=True)
    (theme / "index.theme").write_text(
        "[Icon Theme]\nName=Forma\nComment=Aubergine, apricot and ivory\nInherits=phinger-cursors-dark\n"
    )
    for role, (_, _, aliases) in shapes.items():
        sizes = (24, 32, 48, 64)
        chunks = [chunk(role, size) for size in sizes]
        toc = struct.pack("<4s3I", b"Xcur", 16, 65536, len(sizes))
        offset = 16 + 12 * len(sizes)
        for size, data in zip(sizes, chunks):
            toc += struct.pack("<3I", 0xFFFD0002, size, offset)
            offset += len(data)
        (dest / role).write_bytes(toc + b"".join(chunks))
        for alias in aliases.split():
            (dest / alias).symlink_to(role)


if __name__ == "__main__":
    build(Path(sys.argv[1]))
