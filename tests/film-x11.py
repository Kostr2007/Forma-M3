#!/usr/bin/env python3
"""Usage: film-x11.py APP OUT WIDTH PICOM-CONFIG [dark] [reduced] [--interactive].
Requires installed Forma-style Rofi themes; no session hardware is used.
"""
import os, shutil, runpy, time, sys, json, shlex, subprocess
from types import SimpleNamespace
from pathlib import Path
src=Path(__file__).resolve().parents[1]
helpers=runpy.run_path(str(src/'tests/forma-dock-x11.py'))
qa=helpers['qa']; wait=qa['wait_for']
opts=SimpleNamespace(app=Path(sys.argv[1]).absolute(), out=Path(sys.argv[2]).absolute(), picom=Path(sys.argv[4]).resolve(),qt_scale=1,xft_dpi=96,server_dpi=96,width=int(sys.argv[3]),height=850,picom_arg=[],app_arg=[],software=False,reduced='reduced' in sys.argv,mode='candidate',panel_title=qa['PANEL'])
opts.out.mkdir(exist_ok=True,parents=True)
assert qa['support'].library('X11','*-libx11-*/lib/libX11.so.6').XInitThreads()
interactive = '--interactive' in sys.argv
if interactive:
    # Xephyr is the only client that connects to the parent display.
    spawn = qa['Fixture'].spawn
    def nested_display(self, log, *args):
        if args[0] != 'Xvfb':
            return spawn(self, log, *args)
        with (self.output/'xephyr.log').open('a') as output:
            self.server = subprocess.Popen([
                'Xephyr', self.env['DISPLAY'], '-no-host-grab', '-title',
                'Forma   ·   F5  Поиск    F6  Центр    F7  Календарь    F12  Выход',
                '-screen', f'{opts.width}x{opts.height}', '-dpi','96',
                '-auth', self.env['XAUTHORITY'], '-nolisten','tcp','-noreset'
            ], start_new_session=True, stdout=output, stderr=output)
        self.processes.append(self.server)
        return self.server
    qa['Fixture'].spawn = nested_display

with qa['fixture'](opts,opts.out) as t:
    cfg=Path(t.env['XDG_CONFIG_HOME']); (cfg/'eww').mkdir()
    helpers['fixture_commands'](t,cfg/'eww')
    assert t.capture.compositor(), "missing Picom"
    t.env['QT_FORCE_STDERR_LOGGING']='1'
    t.env['DBUS_SYSTEM_BUS_ADDRESS']='unix:path='+str(t.root/'no-system-bus')
    for cmd in ('m3-popup','paplay','pw-play','wpctl','pavucontrol','m3-toggle','nm-connection-editor','dunstctl',
                'm3-wallpicker','m3-lock','m3-screenshot','systemctl','loginctl','nmcli','i3lock',
                'shutdown','reboot','poweroff','brightnessctl','notify-send','pactl','amixer'):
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
    # Supply real file paths in the private icon root, without consulting the host's application DB.
    local = d/'org.forma.TestDesktop.desktop'
    local.write_text(local.read_text()+'Icon=/run/current-system/sw/share/icons/breeze/apps/48/plasma-media-center.svg\n')
    package=opts.app.resolve().parents[1]
    desktop=package/'share/applications/forma-workspace-panel.desktop'
    (d/desktop.name).write_text(desktop.read_text().replace('Icon=forma-workspace-panel','Icon='+str(package/'share/icons/hicolor/scalable/apps/forma-workspace-panel.svg')))
    if os.environ.get('CURSORS'):
        t.env.update(XCURSOR_PATH=os.environ['CURSORS'],XCURSOR_THEME='Forma',XCURSOR_SIZE='32')
        t.run("xrdb","-merge",input="Xcursor.theme: Forma\nXcursor.size: 32\n")
        t.run("xsetroot","-cursor_name","left_ptr")
    t.run('setxkbmap'  ,'-layout','us')
    app=str(opts.app)
    if os.environ.get("FORMA_DOCK_ROFI"):
        t.env["FORMA_DOCK_ROFI"] = str(Path(os.environ["FORMA_DOCK_ROFI"]).resolve(strict=True))
    components = 'workspaces,overview,shelf,quickSettings,layouts,power,calendar,network,sound,notifications,controls'
    if interactive:
        # GIO on this host also finds system desktop entries in the fallback
        # shelf. Only use Rofi with the private demo catalogue in this mode.
        components = components.replace(',shelf,', ',')
        (d/desktop.name).write_text(
            '[Desktop Entry]\nType=Application\nName=Forma · Рабочие столы\n'
            'Icon='+str(package/'share/icons/hicolor/scalable/apps/forma-workspace-panel.svg')+
            '\nExec=/run/current-system/sw/bin/true\n')
        # Hide any host catalogue entries visible through NixOS GLib.
        for item in Path('/run/current-system/sw/share/applications').glob('*.desktop'):
            if not (d/item.name).exists():
                (d/item.name).write_text('[Desktop Entry]\nType=Application\nHidden=true\n')
    t.spawn('forma.log', app, '--bar', '--resident', '--components', components,
            *(['--reduced-motion'] if opts.reduced else []))
    wait(lambda:t.search('--name','^Forma · Панель i3$'),'dock')
    panel=wait(t.panel,'panel')
    with (t.root/'i3.conf').open('a') as f: f.write('bindsym Mod4+space exec --no-startup-id '+shlex.join([app,'--show','rofiKeyboard'])+'\n')
    if interactive:
        with (t.root/'i3.conf').open('a') as conf:
            for hotkey, route in [('F5','rofiKeyboard'), ('F6','controls'), ('F7','calendar')]:
                conf.write(f'bindsym {hotkey} exec --no-startup-id '+shlex.join([app,'--show',route])+'\n')
            conf.write('bindsym F12 exec --no-startup-id touch '+shlex.quote(str(t.root/'stop'))+'\n')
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
    import math,subprocess
    from PIL import Image
    out=opts.out
    geometry=lambda: [t.capture.geometry(t.ids[k]) for k in ('files','editor')]
    initial=geometry()
    focus=t.ids['editor']
    if os.getenv('STUDIO'):
        t.run(os.environ['FEH'],'--no-fehbg','--bg-fill','/var/lib/m3-sddm/wallpaper.jpg')
        t.command('workspace number 3')
        pause(.4)
    t.capture.move((741,512))
    if interactive:
        print("Forma  ·  F5 Поиск  /  F6 Центр  /  F7 Календарь  /  F12 Завершить",flush=True)
        if os.getenv('FORMA_PREVIEW_CHECK'):
            clk(23 if opts.width < 620 else 43)
            pause(.66)
            assert t.search('--class','[Rr]ofi')
            snap('preview-dock')
            key('Escape')
            pause(.4)
            key('F6')
            wait(lambda:t.input_focus()==panel,'F6')
            shot('preview-center',.75)
            key('Escape')
            pause(.4)
            key('F5')
            pause(.68)
            assert t.search('--class','[Rr]ofi')
            snap('preview-apps')
            key('Escape')
            pause(.35)
            if opts.width == 365:
                # The two slots must represent desks 2 and 3. Check both X11 targets,
                # including a wheel transition beyond the current pair.
                clk(58)
                wait(lambda:t.workspace().startswith('2'), 'compact left key')
                shot('preview-left')
                t.run('xdotool','mousemove','86','30','click','5')
                wait(lambda:t.workspace().startswith('3'), 'wheel 2 to 3')
                t.run('xdotool','click','5')
                wait(lambda:t.workspace().startswith('4'), 'wheel 3 to 4')
                shot('preview-right')
                clk(58)
                wait(lambda:t.workspace().startswith('3'), 'shifted left key')
                shot('preview-return')
            key('F12')
        while t.server.poll() is None and not (t.root/'stop').exists():
            time.sleep(.25)
        if t.server.poll() is not None:
            t.capture = None  # The X11 server has already disconnected.
        sys.exit(0)
    opts.ffmpeg=shutil.which("ffmpeg")
    film=qa['Movie'](t)
    film.start()
    start=time.monotonic()-.35
    clock=lambda:round(time.monotonic()-start,4)
    log={}
    def point(name):
        log[name]=clock()
        (out/'marks.json').write_text(json.dumps(log,indent=2))
    def event(name,call,delay=.65):
        point(name)
        call()
        pause(delay)
    def glide(x,y,d=.23):
        x0,y0=map(int,t.run("xdotool","getmouselocation","--shell").stdout.replace("X=","").replace("Y=","").splitlines()[:2])
        t0=time.monotonic()
        while True:
            u=min(1,(time.monotonic()-t0)/d); f=u*u*(3-2*u)
            t.capture.move((round(x0+f*(x-x0)),round(y0+f*(y-y0))))
            if u>=1:break
            pause(.009)
    def button(name,x,y=30,delay=.58,travel=.20):
        glide(x,y,travel); event(name,lambda:clk(x,y),delay)
    def tap(name,k,delay=.56):event(name,lambda:key(k),delay)
    def press(down):t.run('xdotool','mousedown' if down else 'mouseup','1')
    try:
        if os.getenv('STUDIO'):
            button("calendar",720,travel=.40)
            button("next",872,216,.4)
            button("previous",568,216,.38)
            button("today",789,170)
            button("month",632,170)
            button("vpn",1132)
            button("clock",720,delay=.118)
            event("reverse",lambda:clk(1132),.12)
            event("third",lambda:clk(1204),.52)
            button("inbox",1311)
            button("controls",1356,delay=.78)
            button("full-center",1270,478,.78)
            button("sound",1093,173,.54)
            glide(1146,255)
            event("hold",lambda:press(True),.16)
            event("drag",lambda:glide(1330,257,.44),.06)
            event("return",lambda:glide(1040,257,.50),.06)
            event("release",lambda:press(False),.42)
            button("theme",1210,171)
            button("history",1344,174)
            button("revert",977,173,.08)
            event("tab-reverse",lambda:clk(1216,174))
            button("settings",1134,610)
            tap("back","Escape")
            tap("exit","Escape",.35)
            button("power",1400)
            button("confirm",1212,172,.46)
            tap("cancel","Escape")
            tap("dismiss","Escape",.4)
            button("rofi",50,travel=.64,delay=.8)
            tap('select','Down',.39)
            tap('right','Right',.40)
            tap('again','Down',.12)
            tap('up','Up',.52)
            tap("leave","Escape",.42)
            event("key",lambda:key('Super_L','space'),.68)
            tap('key-down','Down',.56)
            tap('key-exit','Escape',.52)
        else:
            button('overview',370)
            tap('overview-key','Right',.3)
            tap('overview-exit','Escape',.3)
            assert t.input_focus()==focus
            button('clock',720,delay=.105)
            tap('abort','Escape',.25)
            assert t.input_focus()==focus
            button('open',720,delay=.14)
            point('hit'); hit=t.capture.receives(panel,(873,104))
            event('hit-close',lambda:clk(873,104),.44)
            assert t.input_focus()==focus,('did not hit close',hit)
            button('early',1356,delay=.10)
            tap('key-while-moving','Right',.53)
            tap('to-volume','Tab',.20);tap('volume-key','Right',.22)
            tap('close','Escape',.34)
            assert t.input_focus()==focus
            assert geometry()==initial
            glide(1355,30);event("quick",lambda:t.run("xdotool","click","3"),.56)
            button('layout',1142,448)
            button('preview',1125,242)
            assert geometry()==initial
            tap('cancel-layout','Escape',.44)
            assert geometry()==initial
            if t.input_focus()!=panel:
                t.run(app,'--show','quickSettings');pause(.42)
            button('layout-again',1142,448)
            button('preview-again',1125,242)
            button('apply',1048,434)
            final=geometry()
            results.update(before=initial,after=final,hit=hit,focus=t.input_focus(),expected=focus)
            (out/'geometry.json').write_text(json.dumps(results))
            assert abs(final[1][0]-opts.width*.65)<9,results
            if t.input_focus()==panel:tap('dismiss','Escape',.35)
            if t.input_focus()==panel:tap('from-settings','Escape',.35)
            results['restored']=t.input_focus()
            (out/'geometry.json').write_text(json.dumps(results))
            assert t.input_focus()==focus
            button('desk',158)
            button('desk-back',121)
            button('desk-again',158,delay=.09)
            event('desk-reverse',lambda:clk(121),.65)
            t.run(app,'--show','shelf');pause(.4)
            tap('search','f',.42);tap('search-exit','Escape',.34)
            assert t.input_focus()==focus
        point("done")
    finally:
        film.finish()
