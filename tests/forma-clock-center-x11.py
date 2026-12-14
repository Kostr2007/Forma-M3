#!/usr/bin/env python3
"""Check the real clock pill against the output midpoint on a private X11 dock."""
import argparse
import itertools
from pathlib import Path
import runpy
import time
from types import SimpleNamespace

dock = runpy.run_path(str(Path(__file__).with_name('forma-dock-x11.py')))
qa = dock['qa']
parser = argparse.ArgumentParser(description=__doc__)
for name in ('app', 'out', 'picom'):
    parser.add_argument('--' + name, type=lambda s: Path(s).resolve(), required=True)
parser.add_argument('--width', type=int, default=2560)
parser.add_argument('--quiet-media', action='store_true')
args = parser.parse_args()
args.out.mkdir(parents=True, exist_ok=True)
assert qa['support'].library('X11', '*-libx11-*/lib/libX11.so.6').XInitThreads()
options = SimpleNamespace(app=args.app, out=args.out, picom=args.picom, qt_scale=1,
    xft_dpi=96, server_dpi=96, width=args.width, height=800, picom_arg=[], app_arg=[],
    software=False, reduced=False, mode='candidate', panel_title=qa['PANEL'])

with qa['fixture'](options, args.out) as trial:
    config = Path(trial.env['XDG_CONFIG_HOME']) / 'eww'
    config.mkdir()
    dock['fixture_commands'](trial, config)
    if args.quiet_media:
        fixture = trial.root / 'fixture-bin' / 'fixture-command'
        fixture.write_text(fixture.read_text().replace("'show_media':True", "'show_media':False"))
    trial.spawn('forma.log', str(args.app), '--bar', '--resident', '--components',
                dock['components'] + ',calendar,network,sound,notifications,controls')
    qa['wait_for'](lambda: trial.search('--name', '^Forma · Панель i3$'), 'dock did not map')
    trial.capture.move((10, 300))
    time.sleep(.8)
    width = args.width
    raw = trial.capture.capture((0, 15, width, 1))
    pixels = [raw[i:i+3] for i in range(0, len(raw), 4)]
    runs, x = [], 0
    for _, group in itertools.groupby(pixels):
        length = len(list(group))
        if length >= 35:
            runs.append((x, x + length))
        x += length
    # At y=15 the center of the solid horizontal span has the same
    # midpoint as the tile. The end curvature removes a few pixels.
    expected = 174 if width >= 1220 else 66 if width < 620 else 73
    candidates = [(a, b) for a, b in runs if expected - 12 <= b - a <= expected
                  and width * .26 < (a + b) / 2 < width * .78]
    qa['support'].png(args.out / 'dock.png', trial.capture.capture((0, 0, width, 62)), width, 62)
    assert candidates, (candidates, runs)
    a, b = min(candidates, key=lambda span: abs(sum(span) - width))
    center = (a + b) / 2
    print(f'width={width} clock={center} delta={center-width/2:+.1f}', flush=True)
    if width >= 700 or 365 <= width < 620:
        assert abs(center - width / 2) <= 1, 'Clock must center against the output, not the side groups'
    tiled = trial.input_focus()
    trial.capture.click((round(center), 30))
    overlay = qa['wait_for'](trial.panel, 'clock did not open calendar')
    qa['wait_for'](lambda: trial.input_focus() == overlay, 'calendar did not take focus')
    trial.capture.send_keys('Escape')
    qa['wait_for'](lambda: trial.input_focus() == tiled, 'Esc did not return focus')
