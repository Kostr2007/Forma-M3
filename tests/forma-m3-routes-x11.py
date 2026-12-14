#!/usr/bin/env python3
"""Usage: forma-m3-routes-x11.py APP OUT WIDTH PICOM-CONFIG [dark] [reduced].
Requires installed Forma-style Rofi themes; no session hardware is used.
"""
import os, shutil, runpy, time, sys, json, shlex
from types import SimpleNamespace
from pathlib import Path
src=Path(__file__).resolve().parents[1]
helpers=runpy.run_path(str(src/'tests/forma-dock-x11.py'))
qa=helpers['qa']; wait=qa['wait_for']
opts=SimpleNamespace(app=Path(sys.argv[1]).absolute(), out=Path(sys.argv[2]).absolute(), picom=Path(sys.argv[4]).resolve(),qt_scale=1,xft_dpi=96,server_dpi=96,width=int(sys.argv[3]),height=850,picom_arg=[],app_arg=[],software=False,reduced='reduced' in sys.argv,mode='candidate',panel_title=qa['PANEL'])
opts.out.mkdir(exist_ok=True,parents=True)
assert qa['support'].library('X11','*-libx11-*/lib/libX11.so.6').XInitThreads()
with qa['fixture'](opts,opts.out) as t:
    cfg=Path(t.env['XDG_CONFIG_HOME']); (cfg/'eww').mkdir()
    helpers['fixture_commands'](t,cfg/'eww')
    assert t.capture.compositor(), "missing Picom"
    t.env['QT_FORCE_STDERR_LOGGING']='1'
    t.env['DBUS_SYSTEM_BUS_ADDRESS']='unix:path='+str(t.root/'no-system-bus')
    for cmd in ('m3-popup','paplay','pw-play','wpctl','pavucontrol','m3-toggle','nm-connection-editor','dunstctl'):
        (t.root/'fixture-bin'/cmd).symlink_to('fixture-command')
    shutil.copytree(Path.home()/'.config/rofi/themes',cfg/'rofi/themes', symlinks=False, ignore_dangling_symlinks=True)
    palette=cfg/'rofi/themes/m3-palette.rasinc'
    if palette.exists():
        palette.write_text("""* { surface-container: #f5f0f7; surface-container-low: #f3eef5; surface-container-high: #ece6ef;
          surface-container-highest: #e5dfeb; surface-glass: #f5f0f7; panel-color: #f5f0f7;
          on-surface: #211e24; on-surface-variant: #49434c; primary: #674c7c; on-primary: #ffffff;
          secondary-container: #ebddec; on-secondary-container: #271f2c; outline-variant: #cbc3d2; }
""")
    if 'dark' in sys.argv:
        cache=Path(t.env['XDG_CACHE_HOME'])/'m3'
        cache.mkdir(exist_ok=True)
        shutil.copyfile(Path.home()/'.cache/m3/colors.json',cache/'colors.json')
        shutil.copyfile(Path.home()/'.config/rofi/themes/m3-palette.rasinc',palette)
    t.run('setxkbmap','-layout','us')
    app=str(opts.app)
    if os.environ.get("FORMA_DOCK_ROFI"):
        t.env["FORMA_DOCK_ROFI"] = str(Path(os.environ["FORMA_DOCK_ROFI"]).resolve(strict=True))
    t.spawn('forma.log', app,'--bar','--resident','--components','workspaces,overview,shelf,quickSettings,layouts,power,calendar,network,sound,notifications,controls',*(['--reduced-motion'] if opts.reduced else []))
    wait(lambda:t.search('--name','^Forma · Панель i3$'),'dock')
    panel=wait(t.panel,'panel')
    with (t.root/'i3.conf').open('a') as f: f.write('bindsym Mod4+space exec --no-startup-id '+shlex.join([app,'--show','rofiKeyboard'])+'\n')
    t.command('reload')
    t.focus('editor')
    time.sleep(.65)
    results={}
    def show(name):
        t.run(app,'--show',name)
        wait(lambda:t.input_focus()==panel,name)
    def esc():
        t.capture.send_keys('Escape')
        wait(lambda:t.input_focus()==t.ids['editor'],'focus not restored')
    def snap(name): qa['save_frame'](t,name)
    snap('00-dock')
    clean=t.capture.capture((702,112,22,18)) if opts.width >= 900 else None
    if opts.width >= 900:
        show('calendar'); time.sleep(.46)
        results['calendar_to_network']=qa['sample'](t,'01-cross-anchor',lambda:t.capture.click((1132,30)),duration=.75,retain=True,roi=(515,47,909,560))
        assert t.capture.capture((702,112,22,18)) == clean, 'old-calendar contour was left painted'
        g1=t.capture.geometry(panel)
        esc()
        show('calendar'); time.sleep(.45)
        assert t.capture.geometry(panel)==g1, 'cross-anchor moved backing window'
        snap('02-calendar')
        # Include a full clock cycle and leave time to verify the exact quiet tail
        # after an XRender glyph repaint. The 80 ms stability assertion stays intact.
        results['next_month']=qa['sample'](t,'03-next-month',lambda:t.capture.click((870,217)),duration=1.38,retain=True,roi=(530,144,380,355))
        t.capture.click((640,168)); t.capture.send_keys('Right'); time.sleep(.28); snap('04-calendar-today'); t.capture.send_keys('Left'); time.sleep(.3); snap('04-calendar-rapid')
        esc()
    show('controls'); time.sleep(.48); snap('05-center')
    results['tab_to_sound']=qa['sample'](t,'06-tabs',lambda:t.capture.send_keys('Right'),duration=.86,retain=True,roi=(max(0,opts.width-550),75,min(opts.width,550),375))
    snap('07-center-sound')
    t.capture.send_keys('Tab'); t.capture.send_keys('Right')
    snap('07-volume-keyboard')
    if opts.width >= 900:
        results['slider_pressed']=qa['sample'](t,'07-slider-lift',lambda:(t.run('xdotool','mousemove','1010','257','mousedown','1'),time.monotonic())[-1],duration=.72,retain=True,roi=(890,202,520,93))
        t.run('xdotool','mousemove','1333','257'); time.sleep(.09); snap('07-slider-drag')
        t.run('xdotool','mouseup','1')
        time.sleep(.24)
        snap('07-slider-released')
    path=t.root/'actions.log'
    wait(lambda:path.exists() and 'wpctl set-volume' in path.read_text(),'keyboard did not move system volume')
    results['volume_command']=next(line for line in path.read_text().splitlines() if 'wpctl set-volume' in line)
    t.capture.send_keys('Escape'); time.sleep(.35)
    if opts.width == 1440:
        # The crossed microphone targets its own control, even from the keyboard.
        t.capture.click((1265,30))
        wait(lambda:t.input_focus()==panel,'microphone')
        time.sleep(.4);snap('07-microphone')
        t.capture.send_keys('Return')
        wait(lambda:'m3-toggle mic' in path.read_text(), 'mic key dispatched the wrong action')
        assert 'pavucontrol' not in path.read_text()
        esc()
        time.sleep(.24)
        t.capture.click((1356,30));time.sleep(.4)
        t.capture.click((1000,478));time.sleep(.4);snap('07-summary')
        t.capture.click((1000,360));time.sleep(.5);snap('07-summary-sound')
        esc();time.sleep(.24)
    show('overview'); time.sleep(.45); snap('08-space'); esc()
    results['rofi']=qa['sample'](t,'09-rofi-dock',lambda:t.capture.click((45 if opts.width>900 else 23,30)),duration=.70,retain=True,roi=(0,35,min(opts.width,725),350))
    rofi=wait(lambda:t.search('--name','^rofi - drun$'),'real rofi not mapped')
    dockpos=t.capture.geometry(rofi)
    # Geometry alone misses XRender damage from the clock or a status feed.
    # Observe the real junction through at least two clock redraws.
    x=dockpos[0]+22
    top=tuple(t.capture.capture((x,41,1,1))[:3])
    assert max(top)>20,top
    start=time.monotonic()
    count=0
    while time.monotonic()-start<2.15:
        band=t.capture.capture((x,46,1,18))
        assert all(abs(channel-top[i%4])<=3 for i,channel in enumerate(band) if i%4!=3), (top,band)
        count+=1
        time.sleep(.02)
    results['rofi_join']={'rgb':top[::-1],'samples':count,'seconds':round(time.monotonic()-start,2)}
    snap('09-rofi-after-clock')
    t.capture.send_keys('Escape'); wait(lambda:not t.search('--name','^rofi - drun$'),'rofi did not exit')
    wait(lambda:t.input_focus()==t.ids['editor'],'exact focus after dock launcher')
    assert dockpos[1]==48
    time.sleep(.24)
    t.run('xdotool','key','Super_L+space')
    hot=wait(lambda:t.search('--name','^rofi - drun$'),'hotkey route did not open')
    time.sleep(.34); snap('10-rofi-keyboard')
    hotpos=t.capture.geometry(hot)
    assert hotpos[1] > dockpos[1]+35, (hotpos,dockpos)
    results['rofi_geometry']=[dockpos,hotpos]
    for ch in 'formademo':
        t.capture.send_keys(ch)
    t.capture.send_keys('Return')
    wait(lambda:(t.root/'search-launched').is_file(),'real Rofi did not launch the current synthetic result')
    wait(lambda:not t.search('--name','^rofi - drun$'),'hotkey did not close')
    wait(lambda:t.input_focus()==t.ids['editor'],'focus after Rofi')
    results['actual_super_space_and_synthetic_app']=True
    for transition in ('calendar_to_network','tab_to_sound','next_month','slider_pressed'):
        if transition in results:
            assert results[transition]['landing_ms'] is not None, (transition,results[transition])
    log=(opts.out/'forma.log').read_text()
    assert not any(msg in log for msg in ('TypeError','ReferenceError','Binding loop')), log
    results['dark_fixture']='dark' in sys.argv
    (opts.out/'result.json').write_text(json.dumps(results,indent=2))
    print(json.dumps(results))
