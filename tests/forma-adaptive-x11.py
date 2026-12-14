#!/usr/bin/env python3
"""Exercise Forma's responsive dock surfaces using only private X11 windows."""
import argparse
import json
from pathlib import Path
import runpy
import statistics
import time
from types import SimpleNamespace

dock_qa = runpy.run_path(str(Path(__file__).with_name('forma-dock-x11.py')))
qa = dock_qa['qa']
wait = qa['wait_for']
title = 'Редактор технической документации · Сравнение исходной раскладки рабочих пространств'
studio = '1: Редактура технической документации и длинное название рабочего пространства'
focus = '2: Сводный список замечаний к пользовательскому интерфейсу'
accent = bytes((0xab, 0xf3, 0xd2))


def seed(trial):
    config = Path(trial.env['XDG_CONFIG_HOME']) / 'eww'
    config.mkdir()
    dock_qa['fixture_commands'](trial, config)
    trial.run('setxkbmap', '-layout', 'us,ru')
    trial.command(f'rename workspace "{qa["STUDIO"]}" to "{studio}"')
    trial.command(f'rename workspace "{qa["FOCUS"]}" to "{focus}"')
    trial.run('xprop', '-id', hex(trial.ids['editor']), '-f', '_NET_WM_NAME', '8u', '-set', '_NET_WM_NAME', title)
    loc = Path(trial.env['XDG_DATA_HOME']) / 'applications'
    single = loc / 'org.forma.TestDesktop.desktop'
    single.write_text(single.read_text().replace('Name=FormaDemo',
        'Name=FormaDemo · Приложение с длинным русским названием для проверки многозадачности'))
    witness = trial.root / 'fixture-bin' / 'series-witness'
    witness.write_text('#!/bin/sh\nprintf "%s\\n" "$1" > "$FORMA_LAB_ROOT/series-result"\n')
    witness.chmod(0o700)
    for i in range(10):
        (loc / f'org.forma.Fixture{i}.desktop').write_text(
            f'[Desktop Entry]\nType=Application\nName=FormaSeries {i:02} · Длинное название приложения для сравнения результатов\n'
            f'Exec={witness} {i}\n')
    trial.focus('editor')


def shifted_origin(trial, app):
    # Xvfb has one physical RandR output. A QML fixture feeds production layout
    # a secondary output rectangle in global coordinates.
    source = Path(__file__).resolve().parents[1] / 'workspace-native'
    fixture = trial.root / 'shifted-dock.qml'
    fixture.write_text(f'''import QtQuick
import "{source.as_uri()}"
Workspace {{
    id: popup
    Timer {{
        interval: 600; running: true
        onTriggered: popup.openFromDock("power", 982, 142, Qt.rect(212, 97, 810, 655))
    }}
}}
''')
    tiled = trial.capture.geometry(trial.ids['editor'])
    resident = trial.spawn('forma.log', app, '--bar', '--resident', '--qml', str(fixture), '--components', dock_qa['components'])
    popup = wait(trial.panel, 'shifted-origin canvas did not map')
    wait(lambda: trial.input_focus() == popup, 'shifted-origin popup did not get focus')
    time.sleep(.45)
    dock_tiled = trial.capture.geometry(trial.ids['editor'])
    assert dock_tiled[1] - tiled[1] == 60
    tip = trial.capture.capture((970, 147, 25, 1))
    fill = bytes((0xf0, 0xf8, 0xf5))
    columns = [970 + x for x in range(25) if tip[4*x:4*x+3] == fill]
    assert columns and abs(statistics.mean(columns) - 982) <= 2, columns
    top_edge = trial.capture.capture((212, 185, 810, 1))
    body = [212 + x for x in range(810) if top_edge[4*x:4*x+3] == fill]
    assert body and max(body) - min(body) > 370 and min(body) >= 232 and max(body) <= 1002, body[:3] + body[-3:]
    qa['save_frame'](trial, 'shifted-origin')
    trial.capture.send_keys('Escape')
    wait(lambda: trial.input_focus() == trial.ids['editor'], 'shifted-origin Esc did not restore focus')
    assert trial.capture.geometry(trial.ids['editor']) == dock_tiled
    resident.terminate()
    resident.wait(timeout=5)
    return {'simulated_monitor': [212, 97, 810, 655], 'anchor_center': 982,
            'tip_center': statistics.mean(columns), 'body_right': max(body)}


def run(options, config):
    with qa['fixture'](options, options.out) as trial:
        seed(trial)
        app = str(options.app)
        if config.offset:
            result = shifted_origin(trial, app)
            (options.out / 'result.json').write_text(json.dumps(result, indent=2) + '\n')
            print(json.dumps(result))
            return
        resident = trial.spawn('forma.log', app, '--bar', '--resident', '--components', dock_qa['components'])
        wait(lambda: trial.search('--name', '^Forma · Панель i3$'), 'Forma dock did not map')
        overlay = wait(trial.panel, 'Forma popup canvas did not map')
        scale = options.qt_scale
        bar_height = round(60 * scale)
        wait(lambda: dock_qa['workarea_top'](trial) == bar_height, 'i3 did not reserve the native height')
        trial.capture.move((int(0.94 * options.width), int(0.7 * options.height)))
        wait(lambda: accent in trial.capture.capture((0, round(15 * scale), round(185 * scale), 1)),
             'i3 snapshot did not mark the active workspace', timeout=9)
        time.sleep(.25)
        tiled = trial.capture.geometry(trial.ids['editor'])

        def show(page):
            trial.run(app, '--show', page)
            wait(lambda: trial.input_focus() == overlay, f'{page} did not get focus')
            time.sleep(.45)
            assert trial.capture.geometry(trial.ids['editor']) == tiled, page

        def esc():
            trial.capture.send_keys('Escape')
            wait(lambda: trial.input_focus() == trial.ids['editor'], 'Escape did not restore exact X11 focus')
            assert trial.capture.geometry(trial.ids['editor']) == tiled
            time.sleep(.235)

        def frame(name):
            qa['save_frame'](trial, name)

        def snap():
            return trial.capture.capture(trial.canvas)

        def shape_box(raw):
            xs, ys = [], []
            paper = bytes((0xf0, 0xf8, 0xf5))
            for y in range(bar_height, options.height, 3):
                for x in range(0, options.width, 3):
                    at = (y * options.width + x) * 4
                    if raw[at:at+3] == paper:
                        xs.append(x)
                        ys.append(y)
            return (min(xs), min(ys), max(xs), max(ys)) if xs else None

        def bar_pixels():
            return trial.capture.capture((0, round(15 * scale), options.width, 1))

        def anchor_x(normal):
            open_bar = bar_pixels()
            columns = [x for x in range(options.width)
                       if open_bar[4*x:4*x+3] == accent and normal[4*x:4*x+3] != accent]
            assert len(columns) >= 12, 'anchor did not highlight'
            return round((columns[0] + columns[-1]) / 2)

        normal = bar_pixels()
        show('workspaces')
        source = (anchor_x(normal), round(30 * scale))
        final_workspace = shape_box(snap())
        if config.mode == 'measure':
            esc()
            runs = []
            for _ in range(3):
                runs.append(qa['sample'](trial, 'workspaces', lambda: trial.capture.click(source),
                                          roi=(0, bar_height, options.width, options.height - bar_height)))
                esc()
            keys = ('first_pixel_ms', 'landing_ms')
            result = {'samples': runs, 'medians': {
                key: statistics.median(row[key] for row in runs if row[key] is not None)
                for key in keys if any(row[key] is not None for row in runs)}}
        else:
            assert final_workspace and final_workspace[3] - final_workspace[1] > 230 * scale, 'workspace content was unavailable'
            frame('02-workspaces')
            esc()
            frame('01-bar')
            boxes = {'workspaces': final_workspace}
            show('shelf')
            for letter in 'formademo':
                trial.capture.send_keys(letter)
            time.sleep(.42)
            frame('03-search')
            boxes['search'] = shape_box(snap())
            esc()
            show('power')
            trial.capture.send_keys('Tab')
            trial.capture.send_keys('Return')
            time.sleep(.42)
            frame('04-confirmation')
            boxes['confirmation'] = shape_box(snap())
            trial.capture.send_keys('Escape')
            wait(lambda: trial.input_focus() == overlay, 'first Escape should cancel confirmation')
            time.sleep(.22)
            esc()

            if not config.before:
                show('quickSettings')
                frame('05-settings')
                boxes['settings'] = shape_box(snap())
                if config.narrow:
                    for _ in range(8):
                        trial.capture.send_keys('Tab')
                        time.sleep(.04)
                    frame('06-last-setting-focused')
                    # The last control opens Forma power options and never executes power.
                    trial.capture.send_keys('Return')
                    time.sleep(.4)
                    frame('07-last-setting-activated')
                    boxes['last-setting-route'] = shape_box(snap())
                    power_box = boxes['last-setting-route']
                    assert 383 * scale <= power_box[2] - power_box[0] <= 399 * scale, power_box
                    trial.capture.send_keys('Escape')
                    time.sleep(.3)
                esc()
                if config.narrow:
                    show('shelf')
                    trial.capture.send_keys('Control_L', 'a')
                    for letter in 'formaseries':
                        trial.capture.send_keys(letter)
                    time.sleep(.42)
                    for _ in range(11):
                        trial.capture.send_keys('Down')
                    time.sleep(.22)
                    frame('08-last-search-result')
                    trial.capture.send_keys('Return')
                    witness = trial.root / 'series-result'
                    wait(witness.is_file, 'the focused search result did not launch the test witness')
                    assert witness.read_text().strip() == '9'
                    wait(lambda: trial.input_focus() == trial.ids['editor'], 'result launch did not return focus')
                if not config.narrow and options.qt_scale == 1:
                    trial.capture.click(source)
                    captures = []
                    deadline = time.monotonic() + .36
                    while time.monotonic() < deadline:
                        captures.append(snap())
                        time.sleep(.013)
                    settled = snap()
                    motion_frames = [(rect[3] - rect[1], raw) for raw in captures if (rect := shape_box(raw))]
                    final_height = final_workspace[3] - final_workspace[1]
                    for name, fraction in [('09-motion-start', .45), ('10-motion-middle', .87)]:
                        assert motion_frames, 'no exposed surface before end'
                        _, raw = min(motion_frames, key=lambda pair: abs(pair[0] - final_height * fraction))
                        qa['support'].png(options.out / (name + '.png'), raw, options.width, options.height)
                    qa['support'].png(options.out / '11-motion-end.png', settled, options.width, options.height)
                    esc()
                    trial.capture.click(source)
                    time.sleep(.105)
                    assert not trial.capture.receives(overlay, (source[0], bar_height + 15)), 'opening intercepted mouse before landing'
                    trial.capture.send_keys('Escape')
                    wait(lambda: trial.input_focus() == trial.ids['editor'], 'mid-flight Escape did not return focus')
                    trial.capture.click(source)
                    wait(lambda: trial.input_focus() == overlay, 'same-anchor reopening did not reverse')
                    time.sleep(.32)
                    esc()
            result = {'source': source, 'tiled_geometry_unchanged': tiled, 'overlay_boxes': boxes,
                      'resolution': [options.width, options.height], 'scale': scale}
        trial.run(app, '--quit')
        resident.wait(timeout=5)
        (options.out / 'result.json').write_text(json.dumps(result, indent=2) + '\n')
        print(json.dumps(result))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ('app', 'out', 'picom'):
        parser.add_argument('--' + name, type=lambda s: Path(s).resolve(), required=True)
    parser.add_argument('--width', type=int, default=1440)
    parser.add_argument('--height', type=int, default=900)
    parser.add_argument('--scale', type=float, default=1)
    parser.add_argument('--mode', choices=('capture', 'measure'), default='capture')
    parser.add_argument('--before', action='store_true')
    parser.add_argument('--narrow', action='store_true')
    parser.add_argument('--offset', action='store_true')
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    assert qa['support'].library('X11', '*-libx11-*/lib/libX11.so.6').XInitThreads()
    run(SimpleNamespace(app=args.app, out=args.out, picom=args.picom, qt_scale=args.scale, xft_dpi=96, server_dpi=96,
        width=args.width, height=args.height, picom_arg=[], app_arg=[], software=False, reduced=False,
        mode='candidate', panel_title=qa['PANEL']), args)
