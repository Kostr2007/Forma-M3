#!/usr/bin/env python3
"""Real QML render sampling; no --frame, no host DISPLAY or session bus."""
from argparse import ArgumentParser
import contextlib
import ctypes as C
from ctypes.util import find_library
import glob
import json
import os
from pathlib import Path
import re
import secrets
import shlex
import signal
import struct
import subprocess as S
import tempfile
import time
import zlib

W, H = 960, 720
HZ = 90  # Xvfb observation target; not measured monitor hertz.
KEYS = dict(Super_L=0xffeb, Right=0xff53, Left=0xff51, Up=0xff52, Down=0xff54, Escape=0xff1b, F8=0xffc5)
now = time.monotonic_ns
def nsms(x): return round(x/1e6, 2)


def library(soname, pattern):
    candidates = [find_library(soname), *glob.glob('/nix/store/'+pattern)]
    for name in candidates:
        if name:
            try: return C.CDLL(name)
            except OSError: pass
    raise RuntimeError(f'Cannot load lib{soname}; on Nix provide X11 and Xtst')


class XImage(C.Structure):
    _fields_ = [('width',C.c_int), ('height',C.c_int), ('xoffset',C.c_int),
                ('format',C.c_int), ('data',C.c_void_p), ('byte_order',C.c_int),
                ('bitmap_unit',C.c_int), ('bitmap_bit_order',C.c_int), ('bitmap_pad',C.c_int),
                ('depth',C.c_int), ('bytes_per_line',C.c_int), ('bits_per_pixel',C.c_int)]

class Frames:
    def __init__(self, display):
        self.x=library('X11','*-libx11-*/lib/libX11.so.6')
        self.xt=library('Xtst','*-libxtst-*/lib/libXtst.so.6')
        d=C.c_void_p
        win=C.c_ulong
        ptr=C.POINTER
        for lib,name,out,inputs in (
            (self.x,'XOpenDisplay',d,[C.c_char_p]),
            (self.x,'XCloseDisplay',C.c_int,[d]),
            (self.x,'XDefaultRootWindow',win,[d]),
            (self.x,'XGetImage',ptr(XImage),[d,win,C.c_int,C.c_int,C.c_uint,C.c_uint,C.c_ulong,C.c_int]),
            (self.x,'XDestroyImage',C.c_int,[ptr(XImage)]),
            (self.x,'XSync',C.c_int,[d,C.c_int]),
            (self.x,'XKeysymToKeycode',C.c_uint,[d,win]),
            (self.x,'XGetGeometry',C.c_int,[d,win,ptr(win),ptr(C.c_int),ptr(C.c_int),*[ptr(C.c_uint)]*4]),
            (self.x,'XTranslateCoordinates',C.c_int,[d,win,win,C.c_int,C.c_int,ptr(C.c_int),ptr(C.c_int),ptr(win)]),
            (self.xt,'XTestFakeKeyEvent',C.c_int,[d,C.c_uint,C.c_int,C.c_ulong]),
        ):
            f=getattr(lib,name)
            f.restype=out
            f.argtypes=inputs
        self.d=self.x.XOpenDisplay(display.encode())
        if not self.d: raise RuntimeError('Cannot open isolated X server '+display)
        self.root=self.x.XDefaultRootWindow(self.d)

    def close(self): self.x.XCloseDisplay(self.d)

    def keys(self, *names):
        codes=[self.x.XKeysymToKeycode(self.d, KEYS.get(n, ord(n) if len(n)==1 else 0)) for n in names]
        assert all(codes), names
        start=now()
        for code in codes: self.xt.XTestFakeKeyEvent(self.d, code, 1, 0)
        for code in reversed(codes): self.xt.XTestFakeKeyEvent(self.d, code, 0, 0)
        self.x.XSync(self.d,0)
        return start

    def type(self, text):
        start=now()
        for ch in text:
            self.keys(ch)
        return start

    def capture(self, box):
        x,y,w,h=box
        p=self.x.XGetImage(self.d,self.root,x,y,w,h,~0,2)
        assert p,box
        i=p.contents
        try:
            assert (i.bits_per_pixel,i.byte_order,i.bytes_per_line)==(32,0,w*4), (i.bits_per_pixel,i.byte_order,i.bytes_per_line,w)
            return C.string_at(i.data,w*h*4)
        finally: self.x.XDestroyImage(p)

    def geometry(self,xid):
        d=C.byref
        x,y,xx,yy=C.c_int(),C.c_int(),C.c_int(),C.c_int()
        w,h,b,z=(C.c_uint() for _ in range(4))
        r,c=C.c_ulong(),C.c_ulong()
        assert self.x.XGetGeometry(self.d,xid,d(r),d(x),d(y),d(w),d(h),d(b),d(z))
        assert self.x.XTranslateCoordinates(self.d,xid,self.root,0,0,d(xx),d(yy),d(c))
        return xx.value,yy.value,w.value,h.value


def png(path, pix, w,h):
    def chunk(tag, b): return struct.pack('!I',len(b))+tag+b+struct.pack('!I',zlib.crc32(tag+b))
    rows=[]
    for y in range(h):
        line=pix[y*w*4:(y+1)*w*4]
        rgb=bytearray(w*3)
        rgb[::3],rgb[1::3],rgb[2::3]=line[2::4],line[1::4],line[::4]
        rows.append(b'\0'+rgb)
    path.write_bytes(b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',struct.pack('!IIBBBBB',w,h,8,2,0,0,0))+
                     chunk(b'IDAT',zlib.compress(b''.join(rows),2))+chunk(b'IEND',b''))


def clip(box, x,y,w,h):
    bx,by,bw,bh=box
    x+=bx; y+=by
    if not (x>=0 and y>=0 and x+w<=W and y+h<=H):
        raise RuntimeError(f"Geometry outside private fixture: {(x,y,w,h)}; app {box}")
    return x,y,w,h


def green_centroid(pix, w,h):
    """Accent position from actual raster; RGB thresholds exclude users' icons/text."""
    n=xs=ys=0
    for y in range(0,h,4):
        for x in range(0,w,4):
            i=(y*w+x)*4
            b,g,r=pix[i:i+3]
            if g>=213 and b<=165 and r<=219 and g-r>=36 and g-b>=65:
                n+=1;xs+=x;ys+=y
    return [round(xs/n,2),round(ys/n,2)] if n>=10 else None


def trace(cap, label, box, actuate, duration_ms, out, *, landmarks=(), wait_for_scene=False, mid_action=None):
    base=cap.capture(box)
    base_hash=zlib.crc32(base)
    unique={base_hash:base}
    first_ns=actuate()
    samples=[]
    interval=int(1e9/HZ)
    deadline=first_ns+int(duration_ms*1e6)
    slot=first_ns
    secondary_ms=None
    while now()<deadline:
        ns=now()
        if ns<slot:
            time.sleep((slot-ns)/1e9)
        if mid_action is not None and secondary_ms is None and now()-first_ns>=mid_action[0]*1e6:
            secondary_ms=nsms(mid_action[1]()-first_ns)
        pix=cap.capture(box)
        completed=now()
        digest=zlib.crc32(pix)
        samples.append((nsms(completed-first_ns),digest))
        if digest not in unique:
            unique[digest]=pix
        slot+=interval
        if slot<completed-interval: slot=completed+interval
    if not samples: raise RuntimeError('no frames '+label)
    real=[(t,d) for t,d in samples if d!=base_hash]
    if not real: raise AssertionError('no actual pixel response: '+label)
    first,first_hash=real[0]
    primary=[(t,d) for t,d in samples if t<=first+290]
    final=primary[-1][1]
    result={"first_pixel_change_observed_ms":first,"sample_count":len(samples),
            "baseline_shape":f"{box[2]}×{box[3]}",
            "unique_intermediate_pixel_states":len(set(d for _,d in primary)-{base_hash,final}),
            "end":primary[-1][0], "frames":[[round(t,1),hex(d)] for t,d in samples],
            "last_change_in_first_290ms":next((t for (t,d),(old,prior) in reversed(list(zip(primary[1:],primary))) if d!=prior),first)}
    # Patch/region can be one isolated window (PNG), not a screenshot of the user display.
    thumb={"before":base_hash,"first":first_hash,"settled":final}
    origin=first if wait_for_scene else 0
    for target in landmarks:
        _,digest=min(samples, key=lambda a:abs(a[0]-(origin+target)))
        thumb[f"{target:03}"]=digest
    source=out/(label+"-real")
    source.mkdir()
    tracked=[]
    for t,digest in primary:
        if t < max(0,origin-25):continue
        if not tracked or tracked[-1][1]!=digest: tracked.append((t,digest))
    for j,(t,digest) in enumerate(tracked):
        file=f"{j:03}.png"
        png(source/file,unique[digest],box[2],box[3])
    if label in ("right","down","rapid"):
        axis=1 if label=="down" else 0
        start=green_centroid(base,box[2],box[3])
        finish=green_centroid(unique[final],box[2],box[3])
        centers=[(t,green_centroid(unique[digest],box[2],box[3])) for t,digest in tracked]
        result["accent_centroids_px"]=[(t,p) for t,p in centers if p is not None]
        if start is not None and finish is not None:
            span=finish[axis]-start[axis]
            pos=[p[axis] for _,p in centers if p is not None]
            result["accent_start_finish_px"]=[start[axis],finish[axis]]
            result["travel_intermediates"]=len(set(round(x,1) for x in pos if start[axis]+4.0 < x < finish[axis]-4.0))
            result["accent_travel_px"]=span
            result["monotonic_raster_path"]=all(a<=b+4 for a,b in zip(pos,pos[1:]))
            if secondary_ms is not None:
                result["reverse_input_ms"]=secondary_ms
                result["raster_max_excursion_px"]=max(pos)-start[axis]
                result["max_raster_frame_step_px"]=max(abs(a-b) for a,b in zip(pos,pos[1:]))
    (source/"timeline.json").write_text(json.dumps({"input_zero_ms":origin,"frames":[{"ms":t,"file":f"{j:03}.png"} for j,(t,_) in enumerate(tracked)]},indent=2)+"\n")
    for name,digest in thumb.items():
        png(out/f"{label}-{name}.png",unique[digest],box[2],box[3])
    return result


def launch_env(tmp, app, out, reduced=False):
    procs=[]
    @contextlib.contextmanager
    def manager():
        env=dict(os.environ)
        for k in ('DISPLAY','I3SOCK','WAYLAND_DISPLAY','QT_PLUGIN_PATH','QML2_IMPORT_PATH','QML_IMPORT_PATH',
                  'FORMA_LAUNCHER_QUERY_DELAY_MS','FORMA_LAUNCHER_FIXTURE_DELAY_MS','SESSION_MANAGER'):
            env.pop(k,None)
        for k,name in [('HOME','home'),('XDG_CACHE_HOME','cache'),('XDG_CONFIG_HOME','config'),
                           ('XDG_CONFIG_DIRS','system-config'),('XDG_DATA_HOME','data'),
                           ('XDG_DATA_DIRS','system-data'),('XDG_RUNTIME_DIR','run'),('XDG_STATE_HOME','state')]:
            p=tmp/name;p.mkdir(mode=0o700);env[k]=str(p)
        display=next(i for i in range(325,390) if not Path(f"/tmp/.X{i}-lock").exists()
                    and not Path(f"/tmp/.X11-unix/X{i}").exists()
                    and f":{i}"!=os.environ.get("DISPLAY","").partition(".")[0])
        env.update(DISPLAY=f":{display}",XAUTHORITY=str(tmp/"auth"),
                   DBUS_SESSION_BUS_ADDRESS="unix:path="+str(tmp/"no-bus"),XDG_CURRENT_DESKTOP="i3",
                   QT_QPA_PLATFORM="xcb",QT_QUICK_BACKEND="software",QT_FORCE_STDERR_LOGGING="1",LC_ALL="C.UTF-8")
        (tmp/"auth").touch(mode=0o600)
        def run(*cmd):
            return S.run(cmd,env=env,capture_output=True,text=True,timeout=10)
        def logged(log,*cmd):
            with (out/log).open('a') as f:
                p=S.Popen(cmd,env=env,start_new_session=True,stdout=f,stderr=f)
            procs.append(p)
            return p
        def wait_until(callback, what, s=6):
            until=time.monotonic()+s
            while time.monotonic()<until:
                if x:=callback(): return x
                time.sleep(.015)
            raise TimeoutError(what)
        try:
            run('xauth','-f',env['XAUTHORITY'],'add',env['DISPLAY'],'MIT-MAGIC-COOKIE-1',secrets.token_hex(16)).check_returncode()
            logged('xvfb.log','Xvfb',env['DISPLAY'],'-screen','0',f'{W}x{H}x24','-auth',env['XAUTHORITY'],'-nolisten','tcp')
            wait_until(lambda:run('xwininfo','-root').returncode==0,'private Xvfb')
            run('xsetroot','-solid','#294037').check_returncode()
            # Place the window away from the test pointer to avoid hover trails.
            run('xdotool','mousemove','5','5').check_returncode()
            args=[str(app),'--preview']+(['--reduced'] if reduced else [])
            (tmp/'i3').write_text('set $mod Mod4\nfont pango:monospace 8\n'
              f'bindsym $mod+space exec --no-startup-id {shlex.join(args)} >> {shlex.quote(str(out/"app.log"))} 2>&1\n')
            logged('i3.log','i3','-c',str(tmp/'i3'))
            wait_until(lambda:run('i3-msg','-t','get_version').returncode==0,'private i3 IPC')
            yield env,run,wait_until
        finally:
            for p in reversed(procs):
                if p.poll() is None:
                    with contextlib.suppress(ProcessLookupError):os.killpg(p.pid,signal.SIGTERM)
            for p in procs:
                try:p.wait(timeout=2)
                except S.TimeoutExpired:
                    with contextlib.suppress(ProcessLookupError):os.killpg(p.pid,signal.SIGKILL)
                    p.wait()
    return manager()


def record(app,out,reduced,require_travel=False):
    out.mkdir()
    with tempfile.TemporaryDirectory(prefix='forma-live-qa-') as name, launch_env(Path(name),app,out,reduced) as (env,run,wait_until):
        saved=os.environ.get('XAUTHORITY')
        os.environ['XAUTHORITY']=env['XAUTHORITY']
        try: cap=Frames(env['DISPLAY'])
        finally:
            if saved is not None: os.environ['XAUTHORITY']=saved
            else: os.environ.pop('XAUTHORITY',None)
        try:
            results={}
            results['opening']=trace(cap,'opening',(0,0,W,H),lambda:cap.keys('Super_L',' '),
                1150,out,landmarks=(0,22,44,66,100,150,200,270),wait_for_scene=True)
            window=wait_until(lambda:run('xdotool','search','--onlyvisible','--name','Forma M3.*приложения').stdout.strip(),'launcher did not open')
            xid=int(window.splitlines()[0])
            assert run('xdotool','getactivewindow').stdout.strip()==str(xid),'i3 did not focus launcher'
            box=cap.geometry(xid)
            def states():
                return [json.loads(r.group(1)) for line in (out/'app.log').read_text().splitlines()
                       if (r:=re.search(r'forma-launcher-state:(\{.*\})',line))]
            def state():
                found=len(states());cap.keys('F8')
                return wait_until(lambda:(x[-1] if len(x:=states())>found else None),'F8 missing',s=1)
            assert state()['ready'],'catalog did not settle with default, undelayed worker'
            cap.keys('Down')
            time.sleep(.28)
            a=state(); assert a['focus']=='grid',a
            x,y,w,h=box
            roi=clip(box,20,192,w-40,160)
            for label,arrow in [('right','Right'),('down','Down')]:
                results[label]=trace(cap,label,roi,lambda:cap.keys(arrow),345,out,landmarks=(0,22,44,66,100,150,200,270))
                b=state()
                assert b['focus']=='grid' and b['selected']!=a['selected'],(a,b)
                a=b
            if require_travel and not reduced:
                cap.keys('Up'); time.sleep(.25); cap.keys('Left'); time.sleep(.25)
                assert state()['selected']=='browser','rapid QA setup failed'
                results['rapid']=trace(cap,'rapid',roi,lambda:cap.keys('Right'),360,out,
                                       landmarks=(0,22,44,66,100,150,200,270),mid_action=(55,lambda:cap.keys('Left')))
                assert state()['selected']=='browser','rapid right→left did not return to first tile'
            cap.keys('Escape')
            time.sleep(.15)
            assert state()['focus']=='search','Escape failed to return focus to search'
            query_roi=clip(box,20,191,w-40,231)
            results['search']=trace(cap,'search',query_roi,lambda:cap.type('browser'),465,out,
                                    landmarks=(0,22,44,66,100,150,200,270))
            a=state()
            assert a['query']=='browser' and a['selected']=='browser' and a['count']==1,a
            cap.keys('Escape')
            time.sleep(.18)
            assert state()['query']=='','first Escape did not clear query'
            results['closing']=trace(cap,'closing',(0,0,W,H),lambda:cap.keys('Escape'),320,out,
                                     landmarks=(0,22,44,66,100,150,200))
            absent=run('xdotool','search','--onlyvisible','--name','Forma M3.*приложения')
            assert absent.returncode!=0,'Escape did not close the empty launcher'
            results['app']=str(app)
            results['reduced']=reduced
            results['box']=box
            results['sample_target_hz']=HZ
            results['phase_note']='XGetImage completion on isolated Xvfb; no compositor or hardware monitor, no frame sampler or artificial delay.'
            assert 'forma-launcher-mock:' not in (out/'app.log').read_text(),'launcher activated during QA'
            (out/'results.json').write_text(json.dumps(results,indent=2,ensure_ascii=False)+'\n')
            print(json.dumps({k:{a:b for a,b in v.items() if a in ('first_pixel_change_observed_ms','unique_intermediate_pixel_states','travel_intermediates')}
                              for k,v in results.items() if isinstance(v,dict)}),flush=True)
            if require_travel:
                if reduced:
                    assert results["opening"]["unique_intermediate_pixel_states"]<=2,results["opening"]
                    assert all(results[k]["unique_intermediate_pixel_states"]==0 for k in ("right","down","search")), results
                    assert results["closing"]["unique_intermediate_pixel_states"]<=2,results["closing"]
                else:
                    assert results["opening"]["unique_intermediate_pixel_states"]>=5,results["opening"]
                    assert results["search"]["unique_intermediate_pixel_states"]>=4,results["search"]
                    assert results["closing"]["unique_intermediate_pixel_states"]>=4,results["closing"]
                    assert all(results[k]["travel_intermediates"]>=3 and results[k]["monotonic_raster_path"] for k in ("right","down")),results
                    assert results["rapid"]["raster_max_excursion_px"]>30 and abs(results["rapid"]["accent_travel_px"])<4 and results["rapid"]["max_raster_frame_step_px"]<150,results["rapid"]
        finally:
            cap.close()

if __name__=='__main__':
    cli=ArgumentParser(description=__doc__)
    cli.add_argument('app',type=lambda x:Path(x).resolve(strict=True))
    cli.add_argument('output',type=lambda x:Path(x).resolve())
    cli.add_argument('--reduced',action='store_true')
    cli.add_argument('--require-travel',action='store_true',help='Require visible raster movement, not only corner/radius change')
    ns=cli.parse_args()
    record(ns.app,ns.output,ns.reduced,ns.require_travel)
