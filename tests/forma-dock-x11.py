#!/usr/bin/env python3
"""Capture the original Eww dock and Forma's managed dock in a private i3 session."""
import argparse
import json
import os
from pathlib import Path
import runpy
import shutil
import subprocess
import sys
import time
from types import SimpleNamespace

qa = runpy.run_path(str(Path(__file__).with_name('workspace-native-x11.py')))
wait = qa['wait_for']
components = 'workspaces,shelf,quickSettings,layouts,overview,power'


def fixture_commands(trial, eww_config, popup_source=None):
    programs = trial.root / 'fixture-bin'
    programs.mkdir()
    commands = programs / 'fixture-command'
    contents = r'''#!__PYTHON__
import json, os, pathlib, subprocess, sys, time
name=pathlib.Path(sys.argv[0]).name
args=sys.argv[1:]
root=pathlib.Path(os.environ['FORMA_LAB_ROOT'])
if name=='m3' and args==['follow','bar']:
    print(json.dumps({'show_title':True,'show_media':True,'show_tray':True,'show_kbd':True,'show_volume':True,
        'date':True,'seconds':True,'workspaces':5}),flush=True)
    while root.is_dir(): time.sleep(1)
elif name=='m3-eww':
    key=args[0]
    if key=='keyboard':
        def output(value): print({'us':'EN','ru':'RU'}.get(value.strip(),value.strip().upper()[:2]),flush=True)
        output(subprocess.check_output(['xkb-switch','-p'],text=True))
        with subprocess.Popen(['xkb-switch','-W'],stdout=subprocess.PIPE,text=True) as process:
            for row in process.stdout: output(row)
    else:
        outputs={'workspaces':[{'num':1,'focused':True,'visible':True,'urgent':False,'windows':2},
                              {'num':2,'focused':False,'visible':False,'urgent':False,'windows':1}],
            'window':{'active':True,'selected':0,'slots':[{'app':'XTerm','title':'Редактор · тест Forma','icon':''},
                 {'app':'','title':'','icon':''}]},
            'audio':{'vol':48,'mic':71,'muted':False,'micmuted':True,'icon':'volume_down','device':'Тестовые колонки'},
            'network':{'type':'ethernet','name':'Тест','label':'Ethernet','icon':'lan','strength':0,'vpn':True,'wifi':False},
            'media':{'status':'Playing','title':'Утренний эфир','artist':'Тест','playing':True,'active':True},
            'notif':{'paused':False,'waiting':0,'count':2},'notif-history':[], 'weather':{'ok':False}}
        print(json.dumps(outputs.get(key,{}),ensure_ascii=False),flush=True)
        if key in ['workspaces','window','audio','network','media']:
            while root.is_dir(): time.sleep(1)
elif name=='playerctl' and '--follow' in args:
    if '\t' not in args[-1]: sys.exit(98)
    print('Playing\tУтренний эфир\tТест',flush=True)
    while root.is_dir(): time.sleep(1)
else:
    with (root/'actions.log').open('a') as log: print(name+' '+' '.join(args),file=log)
    if name=='m3-bar':
        subprocess.run(['eww','-c',os.environ['FORMA_LAB_EWW'],'open','bar','--arg','h=60'],check=True)
    elif name=='m3-power': sys.exit(99)
'''
    commands.write_text(contents.replace('__PYTHON__',sys.executable))
    commands.chmod(0o700)
    for name in ('m3', 'm3-eww', 'm3-bar', 'm3-osd', 'm3-power', 'm3-settings', 'm3-theme', 'm3-tip', 'playerctl'):
        (programs / name).symlink_to(commands.name)
    if popup_source:
        popup = programs / 'm3-popup'
        popup.write_text(f'#!{shutil.which("bash")}\n' + popup_source.read_text())
        popup.chmod(0o700)
    trial.env['PATH'] = str(programs) + os.pathsep + trial.env['PATH']
    trial.env['FORMA_LAB_ROOT'] = str(trial.root)
    trial.env['FORMA_LAB_EWW'] = str(eww_config)
    witness = programs / 'search-witness'
    witness.write_text('#!/bin/sh\ntouch "$FORMA_LAB_ROOT/search-launched"\n')
    witness.chmod(0o700)
    applications = Path(trial.env['XDG_DATA_HOME']) / 'applications'
    applications.mkdir(parents=True, exist_ok=True)
    (applications / 'org.forma.TestDesktop.desktop').write_text(
        '[Desktop Entry]\nType=Application\nName=FormaDemo\n'
        f'Comment=Синтетическое приложение\nExec={witness}\n')


def workarea_top(trial):
    data = json.loads(trial.run('i3-msg', '-t', 'get_workspaces').stdout)
    return next(row['rect']['y'] for row in data if row['focused'])


def process_tree(pid):
    yield pid
    children = Path(f'/proc/{pid}/task/{pid}/children')
    for child in children.read_text().split():
        yield from process_tree(int(child))


def proc_idle(pid):
    ticks = contexts = 0
    for member in process_tree(pid):
        root = Path('/proc') / str(member)
        stat = (root / 'stat').read_text().rsplit(')', 1)[1].split()
        ticks += sum(int(stat[index]) for index in (11, 12, 13, 14))
        status = (root / 'status').read_text().splitlines()
        contexts += sum(int(line.split(':', 1)[1]) for line in status if 'ctxt_switches:' in line)
    return ticks, contexts


def running(pid):
    try:
        return Path(f'/proc/{pid}/stat').read_text().rsplit(')', 1)[1].split()[0] != 'Z'
    except FileNotFoundError:
        return False


def run(options, baseline, eww_source, theme):
    with qa['fixture'](options, options.out) as trial:
        eww_config = Path(trial.env['XDG_CONFIG_HOME']) / 'eww'
        eww_config.mkdir()
        for path in eww_source.iterdir():
            if path.suffix in ('.yuck','.scss'): shutil.copyfile(path, eww_config / path.name)
        shutil.copyfile(theme, eww_config / 'theme.scss')
        fixture_commands(trial, eww_config, eww_source.parent / 'scripts/m3-popup.sh')
        # Private bus with no connection to the host notification daemon or systray.
        address = f"unix:path={trial.root / 'private-bus'}"
        trial.spawn('dbus.log','dbus-daemon','--session','--nofork', f'--address={address}')
        wait(lambda: (trial.root/'private-bus').is_socket(),'private D-Bus unavailable')
        trial.env['DBUS_SESSION_BUS_ADDRESS'] = address
        trial.run('setxkbmap','-layout','us,ru')
        trial.capture.move((1100, 460))
        starter = ['eww','-c',str(eww_config)]
        trial.spawn('eww.log',*starter,'--no-daemonize','daemon')
        wait(lambda: trial.run(*starter,'ping',check=False).returncode == 0,'Eww daemon unavailable')
        subprocess.run([*starter,'open','bar','--arg','h=60'],env=trial.env,check=True,timeout=22)
        old = wait(lambda: trial.search('--name','^Eww - bar$'),'original bar did not map')
        wait(lambda: workarea_top(trial) == 60,'original Eww did not reserve 60px')
        pilot = trial.spawn('baseline.log',str(baseline),'--resident','--components',components)
        wait(trial.panel,'old Forma anchor did not map')
        time.sleep(.8)
        qa['save_frame'](trial,'01-before-two-panels')
        trial.run(str(baseline),'--quit')
        wait(lambda: pilot.poll() is not None and not trial.panel(),'old Forma did not quit')
        rejected = trial.run(str(options.app),'--bar','--standalone','--components',components,check=False)
        assert rejected.returncode==3 and trial.search('--name','^Eww - bar$')==old, rejected
        trial.run(*starter,'close','bar')
        wait(lambda: workarea_top(trial)==0 and not trial.search('--name','^Eww - bar$'),'old dock did not relinquish reserve')
        resident = trial.spawn('new-dock.log',str(options.app),'--bar','--resident','--components',components)
        dock = wait(lambda: trial.search('--name','^Forma · Панель i3$'),'managed Forma dock did not map')
        wait(lambda: workarea_top(trial)==60,'new dock did not reserve 60px')
        properties = trial.run('xprop','-id',str(dock),'_NET_WM_WINDOW_TYPE','_NET_WM_STRUT_PARTIAL').stdout
        assert '_NET_WM_WINDOW_TYPE_DOCK' in properties and '0, 0, 60, 0' in properties,properties
        assert trial.input_focus()==trial.ids['editor'] and not trial.search('--name','^Eww - bar$')
        time.sleep(1.3)
        trial.capture.click((770,30))
        actions = trial.root / 'actions.log'
        wait(lambda: actions.is_file() and 'playerctl play-pause' in actions.read_text(), 'MPRIS tile did not dispatch play-pause')
        qa['save_frame'](trial,'02-after-one-panel')
        first = qa['sample'](trial,'03-drop',lambda: trial.capture.click((315,30)),retain=True,roi=(10,63,930,590))
        assert first['changed_states']>=4,first
        overlay = wait(trial.panel,'new overlay not mapped')
        wait(lambda: trial.input_focus()==overlay,'dock-to-workspaces did not grab keyboard input')
        trial.capture.send_keys('Escape')
        wait(lambda: trial.input_focus()==trial.ids['editor'],'workspace Escape did not restore exact input focus')
        trial.capture.click((164,30))
        trial.check_arrival('terminal',qa['FOCUS'])
        trial.capture.click((201,30))
        wait(lambda: trial.workspace()=='3','dock could not open an initially empty numbered workspace')
        trial.capture.click((129,30))
        trial.check_arrival('editor',qa['STUDIO'])
        trial.run('xdotool','mousemove','913','30','click','3')
        wait(lambda: trial.search('--name','^Eww - calendar$'),'stock calendar from Forma clock did not map')
        wait(lambda: workarea_top(trial)==60,'calendar created an unexpected second reservation')
        time.sleep(.5)
        qa['save_frame'](trial,'08-legacy-calendar')
        trial.run('m3-popup','close')
        wait(lambda: not trial.search('--name','^Eww - (closer|calendar)$'),'legacy calendar did not close')
        trial.capture.click((1155,30))
        wait(lambda: trial.search('--name','^Eww - control-center$'),'stock controls from Forma network did not map')
        time.sleep(.5)
        qa['save_frame'](trial,'09-legacy-controls')
        trial.run('m3-popup','close')
        trial.run(str(options.app),'--show','quickSettings')
        wait(lambda: trial.input_focus()==overlay,'CLI quick settings did not use resident bar')
        time.sleep(.4)
        qa['save_frame'](trial,'05-native-settings-open')
        trial.capture.send_keys('Escape')
        wait(lambda: trial.input_focus()==trial.ids['editor'],'quick settings Esc failed')
        trial.capture.click((1400,30))
        wait(lambda: trial.input_focus()==overlay,'power overlay did not take focus')
        time.sleep(.45)
        qa['save_frame'](trial,'06-power-simulation')
        trial.capture.send_keys('Tab')
        power = qa['sample'](trial,'10-power-drop',lambda: trial.capture.send_keys('Return'),
                             retain=True,roi=(1000,130,423,310))
        assert power['changed_states']>=4,power
        trial.capture.send_keys('Escape')
        wait(lambda: trial.input_focus()==overlay,'first Escape left power instead of cancelling confirmation')
        time.sleep(.25)
        qa['save_frame'](trial,'11-power-cancelled')
        trial.capture.send_keys('Escape')
        wait(lambda: trial.input_focus()==trial.ids['editor'],'power Esc failed')
        trial.capture.click((55,30))
        wait(lambda: trial.input_focus()==overlay,'cross-anchor shelf opening did not get focus')
        time.sleep(.35)
        trial.capture.click((120,185))
        for letter in 'formademo':
            trial.capture.send_keys(letter)
        time.sleep(.55)
        qa['save_frame'](trial,'04-native-search-open')
        # Refuse Enter if the filtered list still shows another (potentially real) entry.
        pixel_under_first_row = trial.capture.capture((70,258,1,1))
        pixel_outside_the_list = trial.capture.capture((29,258,1,1))
        assert pixel_under_first_row == pixel_outside_the_list, 'shelf did not filter to the synthetic result'
        trial.capture.send_keys('Return')
        wait(lambda: (trial.root/'search-launched').exists(),'Enter did not launch the current desktop file')
        wait(lambda: trial.input_focus()==trial.ids['editor'],'launch did not restore focus')
        time.sleep(.35)
        trials = []
        for _ in range(3):
            trials.append(qa['sample'](trial,'warm workspace click',lambda: trial.capture.click((315,30)),roi=(180,64,680,600)))
            trial.capture.send_keys('Escape')
            wait(lambda: trial.input_focus()==trial.ids['editor'],'warm shelf Esc failed')
            time.sleep(.35)
        start = proc_idle(resident.pid)
        time.sleep(8)
        end = proc_idle(resident.pid)
        assert trial.input_focus()==trial.ids['editor']
        children = list(process_tree(resident.pid))[1:]
        assert children, 'the status subscriptions were not running'
        resident.kill()
        resident.wait(timeout=3)
        wait(lambda: not any(map(running, children)), 'the crashed dock orphaned its status subscribers')
        wait(lambda: workarea_top(trial)==0,'crashed Forma left its reserved area behind')
        trial.run('m3-bar')
        wait(lambda: trial.search('--name','^Eww - bar$') and workarea_top(trial)==60,'fallback did not reserve work area after crash')
        qa['save_frame'](trial,'07-fallback-restored')
        # Isolated fixture only. Do not remove the Home Manager-managed daemon.
        trial.run(*starter,'kill')
        data={'suite':'one bar, private Xvfb+i3+XRender; stock Eww config and synthetic device data',
              'reserve_px':60,'focus_restored':True,'guard_rejected_duplicate':True,
              'closed_space_released':True,'fallback_command_restored_eww':True,
              'cross_anchor_search_exec':True,'legacy_calendar_and_controls':True,'crash_reaps_feeds':True,
              'drop':first,'power_confirmation_drop':power,'warm':trials,
              'idle':{'seconds':8,'process_tree_cpu_ms': (end[0]-start[0])*1000//os.sysconf('SC_CLK_TCK'),
                      'process_tree_main_thread_context_switches':end[1]-start[1]}}
        (options.out/'qa.json').write_text(json.dumps(data,ensure_ascii=False,indent=2)+'\n')
        print(json.dumps(data,ensure_ascii=False))


if __name__ == '__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    for arg in ('app','baseline','out','picom','eww','theme'):
        parser.add_argument('--'+arg,type=lambda path: Path(path).resolve(),required=True)
    args=parser.parse_args()
    args.out.mkdir(parents=True,exist_ok=True)
    assert qa['support'].library('X11','*-libx11-*/lib/libX11.so.6').XInitThreads()
    run(SimpleNamespace(app=args.app,out=args.out,picom=args.picom,qt_scale=1,xft_dpi=96,server_dpi=96,
        width=1440,height=900,picom_arg=[],app_arg=[],software=False,reduced=False,mode='candidate',panel_title=qa['PANEL']),
        args.baseline,args.eww,args.theme)
