#!/usr/bin/env python3
"""Usage: forma-joins-x11.py APP OUT PICOM-CONFIG. Uses a private i3 session."""
import os, shutil, runpy, time, sys, json
from types import SimpleNamespace
from pathlib import Path
src=Path(__file__).resolve().parents[1]
helpers=runpy.run_path(str(src/'tests/forma-dock-x11.py'))
qa=helpers['qa']; wait=qa['wait_for']
opts=SimpleNamespace(app=Path(sys.argv[1]).absolute(), out=Path(sys.argv[2]).absolute(), picom=Path(sys.argv[3]).resolve(),qt_scale=1,xft_dpi=96,server_dpi=96,width=1440,height=850,picom_arg=[],app_arg=[],software=False,reduced=False,mode='candidate',panel_title=qa['PANEL'])
opts.out.mkdir(exist_ok=True,parents=True)
assert qa['support'].library('X11','*-libx11-*/lib/libX11.so.6').XInitThreads()
with qa['fixture'](opts,opts.out) as t:
    cfg=Path(t.env['XDG_CONFIG_HOME']); (cfg/'eww').mkdir()
    helpers['fixture_commands'](t,cfg/'eww')
    for cmd in ('wpctl','m3-toggle','pw-play','paplay','m3-popup','dunstctl','pavucontrol','nm-connection-editor'):
        (t.root/'fixture-bin'/cmd).symlink_to('fixture-command')
    t.env['DBUS_SYSTEM_BUS_ADDRESS']='unix:path='+str(t.root/'no-system-bus')
    t.env['QT_FORCE_STDERR_LOGGING']='1'
    shutil.copytree(Path.home()/'.config/rofi/themes',cfg/'rofi/themes',symlinks=False,ignore_dangling_symlinks=True)
    colors=Path(t.env['XDG_CACHE_HOME'])/'m3'
    colors.mkdir()
    shutil.copyfile(Path.home()/'.cache/m3/colors.json',colors/'colors.json')
    t.run('setxkbmap','-layout','us')
    app=str(opts.app)
    if os.environ.get("FORMA_DOCK_ROFI"):
        t.env["FORMA_DOCK_ROFI"] = str(Path(os.environ["FORMA_DOCK_ROFI"]).resolve(strict=True))
    t.spawn('forma.log', app,'--bar','--resident','--components','workspaces,overview,shelf,quickSettings,layouts,power,calendar,network,sound,notifications,controls')
    wait(lambda:t.search('--name','^Forma · Панель i3$'),'dock')
    panel=wait(t.panel,'panel')
    t.focus('editor')
    time.sleep(.65)
    snap = lambda n: qa['save_frame'](t,n)
    # Calendar middle is far to the left of the network panel even during morph.
    # Stay left of the XTerm cursor, whose shape changes with X focus.
    old=(645,77,70,420); new=(1110,65,70,95)
    gap=(1000,52,75,7)
    untouched=t.capture.capture(gap)
    blank=t.capture.capture(old)
    blanknew=t.capture.capture(new)
    bounds=[t.capture.geometry(t.ids[k]) for k in ('files','editor')]
    t.capture.click((720,30))
    wait(lambda:t.input_focus()==panel,'calendar focus')
    time.sleep(.36); snap('01-calendar')
    seen=t.capture.capture(old)
    assert seen!=blank
    geom=t.capture.geometry(panel)
    measurements=[]
    start=t.capture.click((1132,30))
    captured=[]
    for i in range(34):
        remain=start+i*.012-time.monotonic()
        if remain>0: time.sleep(remain)
        frame=t.capture.capture(t.canvas)
        captured.append((round((time.monotonic()-start)*1000),frame))
    # Analyze after capture so Python's per-pixel work cannot hide the overlap.
    for stamp,frame in captured:
        assert qa['crop'](frame,1440*4,gap)==untouched, 'the contour crossed the gap between dock buttons'
        srcOld=qa['crop'](frame,1440*4,old)
        srcNew=qa['crop'](frame,1440*4,new)
        old_value=round(sum(abs(x-y) for j,(x,y) in enumerate(zip(srcOld,blank)) if j%4!=3)/len(srcOld),2)
        new_value=round(sum(abs(x-y) for j,(x,y) in enumerate(zip(srcNew,blanknew)) if j%4!=3)/len(srcNew),2)
        measurements.append([stamp,old_value,new_value])
    time.sleep(.29)
    snap('02-network')
    assert t.capture.geometry(panel)==geom
    assert t.capture.capture(old)==blank
    initial=measurements[0][1]
    substeps=[i for i,(_,a,b) in enumerate(measurements) if 5 < a < initial-6]
    for i in [0,*substeps[::max(1,len(substeps)//4)],len(measurements)-1]:
        qa['support'].png(opts.out/(f'handoff-{i:02}.png'),captured[i][1],1440,850)
    print(json.dumps(measurements))
    assert len(substeps)>=2 and len({measurements[i][1] for i in substeps})>=2, f'old panel vanished before there were retreat frames: {measurements}'
    assert measurements[substeps[0]][0] < 100, measurements
    assert any(ms < 100 and a > 5 and b > 5 for ms,a,b in measurements), measurements
    assert all(a < 1 and b > 5 for _,a,b in measurements[-5:]), measurements
    assert t.capture.capture(new) != blanknew
    assert [t.capture.geometry(t.ids[k]) for k in ('files','editor')] == bounds
    # Rapid reversal through the dock, without waiting to land between clicks.
    t.capture.click((720,30)); time.sleep(.050)
    t.capture.click((1132,30)); time.sleep(.035)
    t.capture.click((720,30)); time.sleep(.55)
    assert t.capture.capture(old)!=blank
    t.capture.send_keys('Escape')
    wait(lambda:t.input_focus()==t.ids['editor'],'focus after interrupt')
    time.sleep(.28)
    # Both directions, during takeoff and in the middle. No queued page may
    # steal focus after Escape or replace the third selection once it lands.
    t.capture.click((1204,30))
    time.sleep(.4)
    sound=(1067,206,314,165)
    # Keep the focus outline in the comparison, including the reused status action.
    expected=t.capture.capture(sound)
    snap("sound-reference")
    t.capture.send_keys('Escape')
    time.sleep(.3)
    assert t.capture.capture(sound)!=expected
    for a,b in [(720,1132),(1132,720)]:
        for dt in (.040,.120):
            for third in (False,True):
                t.capture.click((a,30))
                wait(lambda:t.input_focus()==panel,'original panel did not acquire focus')
                time.sleep(.34)
                t.capture.click((b,30))
                time.sleep(dt)
                if third:
                    t.capture.click((1204,30))
                    time.sleep(.45)
                    assert t.input_focus()==panel, (a,b,dt,t.input_focus())
                    # Separate renders can differ at a few antialiased text edges.
                    # Within a single visit the resting crop must be bit-identical.
                    actual=t.capture.capture(sound)
                    snap(f"sound-{a}-{int(dt*1000)}")
                    changes=[abs(x-y) for i,(x,y) in enumerate(zip(actual,expected)) if i%4!=3 and x!=y]
                    print('sound crop',a,b,dt,'changed channels',len(changes),'max',max(changes,default=0))
                    assert len(changes)<=150 and max(changes,default=0)<=4, (a,b,dt)
                    time.sleep(.09)
                    assert t.input_focus()==panel and t.capture.capture(sound)==actual, (a,b,dt,'unstable sound panel')
                t.capture.send_keys('Escape')
                wait(lambda:t.input_focus()==t.ids['editor'],'exact task focus')
                time.sleep(.32)
                assert t.input_focus()==t.ids['editor'] and t.capture.geometry(panel)==geom
                assert t.capture.capture(old)==blank and t.capture.capture(new)==blanknew
                assert [t.capture.geometry(t.ids[k]) for k in ('files','editor')] == bounds
    t.capture.click((51,30))
    rofi=wait(lambda:t.search('--name','^rofi - drun$'),'real rofi')
    time.sleep(.66)
    snap('03-rofi')
    x,y,width,height=t.capture.geometry(rofi)
    assert y==48,(x,y,width,height)
    rgb=lambda x,y: tuple(t.capture.capture((x,y,1,1))[0:3][::-1])
    points=[rgb(56,i) for i in (38,46,49,51,55,59,63)]
    print('ROFI POINTS',points)
    expected=rgb(56,59)
    assert all(max(abs(a-b) for a,b in zip(expected,v))<=7 for v in points),points
    t.capture.send_keys('Escape')
    wait(lambda:t.input_focus()==t.ids['editor'],'focus after Rofi')
    (opts.out/'verified.json').write_text(json.dumps({'handoff':measurements,'transition_frames':len(substeps),'geometry':geom,'rofi_join_rgb':points},indent=2))
