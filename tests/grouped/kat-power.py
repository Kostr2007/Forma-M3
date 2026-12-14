from lab import app, opts, out, qa, setup, wait, pause, frame
from pathlib import Path
import json, os, shutil,sys
stage=Path(sys.argv[5])
with qa['fixture'](opts,out) as t:
    assert t.env['DISPLAY']!=os.environ.get('DISPLAY',':0') and t.env['DISPLAY']!=':0'
    setup(t)
    cfg=Path(t.env['XDG_CONFIG_HOME'])/'eww'
    for f in (Path.home()/'.config/eww').iterdir():
        if f.suffix in {'.yuck','.scss'}: shutil.copyfile(f,cfg/f.name)
    shutil.copyfile(stage/'bar.yuck',cfg/'bar.yuck')
    addr='unix:path='+str(t.root/'mockbus')
    t.spawn('dbus.log','dbus-daemon','--session','--nofork','--address='+addr)
    wait(lambda:(t.root/'mockbus').is_socket(),'private bus')
    t.env.update(DBUS_SESSION_BUS_ADDRESS=addr,DBUS_SYSTEM_BUS_ADDRESS=addr,XDG_SESSION_ID='fixture-i3')
    receipt=out/'calls.txt'; receipt.touch()
    t.spawn('mock.log',sys.executable,str(stage/'mock-login.py'),str(receipt))
    wait(lambda:'ready' in (out/'mock.log').read_text(),'mock not registered')
    t.spawn('eww.log','eww','--no-daemonize','daemon')
    wait(lambda:t.run('eww','ping',check=False).returncode==0,'private eww')
    pause(.3)
    clean=frame(t).tobytes()
    t.run('eww','open','bar','--arg','h=60')
    pause(.45)
    def old(): return t.search('--name','^Eww - bar$')
    old_id=old()
    if old_id:
        geo=t.capture.geometry(old_id)
        props=t.run('xprop','-id',str(old_id),'_NET_WM_STRUT_PARTIAL').stdout
        print('legacy default',geo,props,flush=True)
        assert geo[2]<=32 and geo[3]<=20 and ('not found' in props or '= 0, 0, 0, 0,' in props), (geo,props)
    assert frame(t).tobytes()==clean,'legacy caller changed a visible pixel'
    t.run('eww','close','bar')
    t.run('eww','open','forma-rescue-bar','--arg','h=60')
    old_id=wait(lambda:t.search('--name','^Eww - forma-rescue-bar$'),'legacy rescue')
    props=t.run('xprop','-id',str(old_id),'_NET_WM_STRUT_PARTIAL').stdout
    assert '= 0, 0, 60,' in props,props
    t.run('eww','close','forma-rescue-bar')
    t.spawn('forma.log',str(app),'--bar','--resident','--allow-power-actions','--components','workspaces,power,controls')
    wait(lambda:t.search('--name','^Forma · Панель i3$'),'native bar')
    panel=wait(t.panel,'power panel')
    t.focus('editor')
    key=t.capture.send_keys
    def open_power():
        t.run(str(app),'--show','power')
        wait(lambda:t.input_focus()==panel,'power focus')
        pause(.4)
    for n,name in enumerate(('Suspend','Reboot','PowerOff','TerminateSession')):
        open_power()
        for _ in range(n):key('Tab')
        key('Return'); pause(.3)
        if n==0:
            frame(t,(opts.width-475,0,475,470)).save(out/'confirm.png')
            key('Return'); pause(.2)
            assert receipt.read_text()=='','Enter on cancel sent a request'
            key('Return'); pause(.25)
        key('Tab'); key('Return')
        wait(lambda:len(receipt.read_text().splitlines())==n+1,'missing '+name)
        line=receipt.read_text().splitlines()[-1]
        assert line.startswith(name+' '),line
        if n==1:
            pause(.4)
            frame(t,(opts.width-475,0,475,470)).save(out/'denied.png')
        key('Escape'); pause(.18); key('Escape'); pause(.3)
        assert t.input_focus()==t.ids['editor']
    print(receipt.read_text(),flush=True)
