#!/usr/bin/env python3
"""Compare local carrier rectangles and normalized elliptical corner radii; no RGB/font comparison."""
import json
import re
from pathlib import Path
import sys

browser = json.loads(Path(sys.argv[1]).read_text())
native = Path(sys.argv[2])
limit = 4
radius_limit = 3

def used_radii(value, w, h):
    tokens = re.findall(r"calc\([^)]+\)|[.\d]+(?:%|px)", value)
    if len(tokens) == 1: tokens *= 4
    assert len(tokens) == 4, value
    def terms(token, length):
        return sum(float(n) * (length/100 if unit == "%" else 1)
                   for n, unit in re.findall(r"([.\d]+)(%|px)", token))
    x, y = [terms(t,w) for t in tokens], [terms(t,h) for t in tokens]
    den = (x[0]+x[1],x[2]+x[3],y[0]+y[3],y[1]+y[2])
    scale = min(1, *(n/d for n,d in zip((w,w,h,h),den) if d))
    return [(u*scale,v*scale) for u,v in zip(x,y)]

for direction in ("forward", "reverse"):
    maximum = 0
    radius_max = 0
    count = 0
    for frame in browser["frames"][direction]:
        if not frame["shape"]:
            continue  # Both engines hand off to their real interactive widget at 250 ms.
        t = frame["frame"]
        window = frame["panel"]
        css = frame["shape"][0]["rect"]
        sample = json.loads((native / f"power-{direction}-{t}.txt").read_text())
        qt = sample["pose"]
        deltas = [abs(css["x"]-window["x"]-qt["x"]), abs(css["y"]-window["y"]-qt["y"]),
                  abs(css["width"]-qt["w"]), abs(css["height"]-qt["h"])]
        css_radii = used_radii(frame["shape"][0]["radius"], css["width"], css["height"])
        r_delta = max(abs(a-b) for left,right in zip(css_radii,sample["usedRadii"]) for a,b in zip(left,right))
        radius_max = max(radius_max,r_delta)
        maximum = max(maximum, *deltas)
        count += 1
        print(f"{direction} {t:>3}ms | rect {max(deltas):.3f}px, corner radii {r_delta:.3f}px")
    assert count == 5 and maximum <= limit, (direction,count,maximum)
    assert radius_max <= radius_limit, (direction,radius_max)
    print(f"{direction}: PASS 5 carrier rectangles; worst rect {maximum:.3f}px, worst axis radius {radius_max:.3f}px")
