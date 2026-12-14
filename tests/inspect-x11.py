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
    # Synthetic applications and real icons make the selection trajectory visible.
    icons=["utilities-terminal","system-file-manager","preferences-system","accessories-text-editor","gwenview","kate","elisa","okular","accessories-calculator"]
    for i,name in enumerate(["Терминал","Файлы","Параметры","Заметки","Галерея","Проекты","Музыка","Документы","Калькулятор"]):
        d=Path(t.env['XDG_DATA_HOME'])/'applications'; d.mkdir(exist_ok=True,parents=True)
        (d/f"sample{i}.desktop").write_text(f"[Desktop Entry]\nType=Application\nName={name}\nIcon=/run/current-system/sw/share/icons/breeze/apps/48/{icons[i]}.svg\nExec=/run/current-system/sw/bin/true\n")
    t.run('setxkbmap' ,'-layout','us')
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
    clk=lambda x,y=30:t.capture.click((x,y))
    key=t.capture.send_keys
    pause=time.sleep
    def shot(name,sec=.46):
        pause(sec); snap(name)
    for name in ['controls','quickSettings','layouts','power','notifications','sound','network','shelf','overview','calendar']:
        show(name); shot(name)
        if name=='controls':
            for tab in range(1,4):
                key("Right"); shot("tab"+str(tab))
        if name=='power':
            key("Return");shot("confirm")
            if t.input_focus()==panel:key("Escape");pause(.32)
        if t.input_focus()==panel: esc()
        pause(.25)
    clk(43);shot('launcher')
    key('Down');shot('moved')
    key('Escape')
