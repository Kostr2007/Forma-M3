// AV-specific BiDi harness, adapted from the existing tests/bidi.mjs.
import crypto from 'node:crypto';
import { spawn, execFileSync } from 'node:child_process';
import { mkdir, mkdtemp, rm, writeFile } from 'node:fs/promises';
import { createServer } from 'node:net';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { existsSync } from 'node:fs';

const delay=ms=>new Promise(r=>setTimeout(r,ms));
async function disposableDisplay(profile){
  const env={...process.env};
  for(const name of ['DISPLAY','WAYLAND_DISPLAY','I3SOCK','MOZ_HEADLESS','SESSION_MANAGER']) delete env[name];
  for(const [name,path] of Object.entries({HOME:'home',XDG_DATA_HOME:'data',XDG_CACHE_HOME:'cache',XDG_CONFIG_HOME:'config',XDG_RUNTIME_DIR:'run'})){
    env[name]=join(profile,path); await mkdir(env[name],{mode:0o700});
  }
  env.DBUS_SESSION_BUS_ADDRESS='unix:path='+join(profile,'no-session-bus');
  env.PULSE_SERVER='unix:'+join(profile,'no-pulse');
  env.PIPEWIRE_REMOTE=join(profile,'no-pipewire');
  env.PULSE_CLIENTCONFIG=join(profile,'pulse.conf');
  await writeFile(env.PULSE_CLIENTCONFIG,'autospawn = no\n',{mode:0o600});
  env.ALSA_CONFIG_PATH=join(profile,'asound.conf');
  await writeFile(env.ALSA_CONFIG_PATH,'pcm.!default { type null }\n',{mode:0o600});
  env.XAUTHORITY=join(profile,'authority');
  await writeFile(env.XAUTHORITY,'',{mode:0o600});
  for(let n=471;n<550;n++) if(!existsSync('/tmp/.X'+n+'-lock')&&!existsSync('/tmp/.X11-unix/X'+n)){
    env.DISPLAY=':'+n;break;
  }
  if(!env.DISPLAY)throw Error('No unused isolated Xvfb display');
  const processes=[];
  const clean=()=>{
    for(const p of processes.reverse()) if(p.exitCode===null){
      try{process.kill(-p.pid,'SIGTERM');}catch{}
    }
  };
  const exec=(cmd,args)=>execFileSync(cmd,args,{env,timeout:1200,stdio:'ignore'});
  const start=(cmd,args)=>{
    const p=spawn(cmd,args,{env,detached:true,stdio:'ignore'});
    processes.push(p);return p;
  };
  async function ready(name,cmd,args){
    for(let i=0;i<60;i++){
      if(processes.some(p=>p.exitCode!==null))throw Error(name+' subprocess exited');
      try{exec(cmd,args);return;}catch{}
      await delay(35);
    }
    throw Error(name+' not ready');
  }
  try{
    exec('xauth',['-f',env.XAUTHORITY,'add',env.DISPLAY,'MIT-MAGIC-COOKIE-1',crypto.randomBytes(16).toString('hex')]);
    start('Xvfb',[env.DISPLAY,'-screen','0','1600x1080x24','-auth',env.XAUTHORITY,'-nolisten','tcp']);
    await ready('private Xvfb','xwininfo',['-root']);
    const config=join(profile,'i3.conf');await writeFile(config,'font pango:monospace 8\n');
    start('i3',['-c',config]);
    await ready('private i3','i3-msg',['-t','get_version']);
    const audioSocket=join(profile,'no-pulse');
    const pulse=process.env.FORMA_QA_PULSEAUDIO||'pulseaudio';
    start(pulse,['-n','--daemonize=no','--exit-idle-time=-1','--use-pid-file=no','--disable-shm=1',
      '--load=module-null-sink sink_name=forma_qa_null',
      '--load=module-native-protocol-unix socket='+audioSocket+' auth-anonymous=1']);
    for(let i=0;i<60&&!existsSync(audioSocket);i++){
      if(processes.some(p=>p.exitCode!==null))throw Error('private PulseAudio null sink exited');
      await delay(35);
    }
    if(!existsSync(audioSocket))throw Error('private PulseAudio null sink did not start');
    return {env,clean};
  }catch(e){clean();throw e;}
}
export async function launch({ reduced = false, headed = false } = {}) {
  const profile = await mkdtemp(join(tmpdir(), 'forma-qa-av-browser-'));
  let display;
  try { display=await disposableDisplay(profile); }
  catch(e){await rm(profile,{force:true,recursive:true});throw e;}
  const server = createServer();
  await new Promise((ok, no) => server.once('error', no).listen(0, '127.0.0.1', ok));
  const port = server.address().port;
  await new Promise(ok => server.close(ok));
  // These preferences affect only this throwaway headless profile.
  await writeFile(join(profile, 'user.js'), [
    'user_pref("browser.shell.checkDefaultBrowser", false);',
    'user_pref("browser.startup.homepage_override.mstone", "ignore");',
    'user_pref("browser.startup.page", 0);',
    'user_pref("network.captive-portal-service.enabled", false);',
    'user_pref("network.connectivity-service.enabled", false);',
    'user_pref("toolkit.telemetry.enabled", false);',
    'user_pref("media.volume_scale", "0.0");',
    'user_pref("layout.frame_rate", 60);',
    'user_pref("layout.throttled_frame_rate", 60);',
    'user_pref("dom.min_background_timeout_value", 1);',
    `user_pref("ui.prefersReducedMotion", ${Number(reduced)});`
  ].join('\n'));
  const browser = spawn(process.env.FORMA_BROWSER || 'firefox', [
    ...(headed?[]:['--headless']), '--no-remote', '--profile', profile,
    '--remote-debugging-port', String(port), 'about:blank'
  ], { env: headed?display.env:{...display.env,MOZ_HEADLESS:'1'} });
  let ws;
  const closed = new Promise(ok => browser.once('close', ok));
  const close = async () => {
    ws?.close();
    browser.kill('SIGTERM');
    const kill = setTimeout(() => browser.kill('SIGKILL'), 3000);
    await closed;
    clearTimeout(kill);
    display?.clean();
    await rm(profile, { recursive: true, force: true });
  };
  try {
    await new Promise((ok, no) => {
      let log = '';
      const timeout = setTimeout(() => no(new Error('Browser startup timeout: ' + log)), 12000);
      browser.on('error', e => { clearTimeout(timeout); no(e); });
      browser.on('close', code => { clearTimeout(timeout); no(new Error(`Browser exited ${code}: ${log}`)); });
      const read = chunk => {
        log = (log + chunk).slice(-4096);
        if (log.includes('WebDriver BiDi listening')) {
          clearTimeout(timeout);
          ok();
        }
      };
      browser.stderr.on('data', read);
      browser.stdout.on('data', read);
    });
    ws = new WebSocket(`ws://127.0.0.1:${port}/session`);
    await new Promise((ok, no) => {
      const t = setTimeout(() => no(new Error('BiDi WebSocket startup timeout')), 5000);
      ws.addEventListener('open', () => { clearTimeout(t); ok(); }, { once: true });
      ws.addEventListener('error', () => { clearTimeout(t); no(new Error('Cannot open BiDi WebSocket')); }, { once: true });
    });
    let count = 0;
    const pending = new Map(), events = [];
    ws.addEventListener('message', ({ data }) => {
      const event = JSON.parse(data);
      if (event.type === 'event') { events.push(event); return; }
      const item = pending.get(event.id);
      if (!item) return;
      clearTimeout(item.timer);
      pending.delete(event.id);
      event.type === 'success' ? item.ok(event.result) : item.no(new Error(event.error + ': ' + event.message));
    });
    const call = (method, params = {}) => new Promise((ok, no) => {
      const id = ++count;
      const timer = setTimeout(() => { pending.delete(id); no(new Error('BiDi timeout: ' + method)); }, 10000);
      pending.set(id, { ok, no, timer });
      ws.send(JSON.stringify({ id, method, params }));
    });
    const { capabilities } = await call('session.new', { capabilities: {} });
    await call('session.subscribe', { events: ['log.entryAdded'] });
    const { contexts } = await call('browsingContext.getTree');
    const context = (contexts.find(ctx=>ctx.url==='about:blank')||contexts[0]).context;
    const activate=()=>call('browsingContext.activate',{context});
    const preload = declaration => call('script.addPreloadScript', { functionDeclaration: declaration, contexts:[context] });
    const evaluate = async code => {
      const response = await call('script.evaluate', {
        expression: `(async () => JSON.stringify(await (${code})))()`,
        target: { context }, awaitPromise: true
      });
      if (response.type !== 'success') throw new Error(response.exceptionDetails.text);
      return response.result.type === 'string' ? JSON.parse(response.result.value) : undefined;
    };
    const screenshot = async path => {
      const { data } = await call('browsingContext.captureScreenshot', { context, origin: 'viewport' });
      await writeFile(path, Buffer.from(data, 'base64'));
    };
    const viewport = (width, height) => call('browsingContext.setViewport', { context, viewport: { width, height }, devicePixelRatio: 1 });
    const navigate = url => call('browsingContext.navigate', { context, url, wait: 'complete' });
    const key = value => call('input.performActions', {
      context, actions: [{ type: 'key', id: 'forma-keyboard', actions: [{ type: 'keyDown', value }, { type: 'keyUp', value }] }]
    });
    const keys = async (...values) => { for (const value of values) await key(value); };
    const click = async selector => {
      const rect = await evaluate(`(() => {
        const node = document.querySelector(${JSON.stringify(selector)});
        if (!node) return null;
        node.scrollIntoView({ block: 'nearest', inline: 'nearest' });
        const { x, y, width, height } = node.getBoundingClientRect();
        const cx = Math.round(x + width / 2), cy = Math.round(y + height / 2);
        return node.contains(document.elementFromPoint(cx, cy)) ? { cx, cy } : null;
      })()`);
      if (!rect) throw new Error('Element not pointer accessible: ' + selector);
      await call('input.performActions', {
        context, actions: [{ type: 'pointer', id: 'forma-pointer', parameters: { pointerType: 'mouse' }, actions: [
          { type: 'pointerMove', origin: 'viewport', x: rect.cx, y: rect.cy, duration: 0 },
          { type: 'pointerDown', button: 0 }, { type: 'pointerUp', button: 0 }
        ] }]
      });
    };
    const keyChord = (...values) => call('input.performActions',{
      context,actions:[{type:'key',id:'forma-keyboard',actions:[
        ...values.map(value=>({type:'keyDown',value})),
        ...values.slice().reverse().map(value=>({type:'keyUp',value}))
      ]}]
    });
    return { close, evaluate, screenshot, viewport, navigate, activate, preload, key, keys, keyChord, click, events, capabilities };
  } catch (e) {
    await close();
    throw e;
  }
}
