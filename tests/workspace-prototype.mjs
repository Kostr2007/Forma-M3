import { mkdir, mkdtemp, readFile, writeFile } from 'node:fs/promises';
import { rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { createHash } from 'node:crypto';
import { launch } from './bidi.mjs';

const preview = process.env.FORMA_WORKSPACE_URL || new URL('../prototype/workspace.html', import.meta.url).href;
const out = resolve(process.argv[2] || '.qa-output/workspace');
await mkdir(out, { recursive: false });
const sha256 = preview.startsWith('file:') ? createHash('sha256').update(await readFile(new URL(preview))).digest('hex') : undefined;
const wait = (ms = 270) => new Promise(ok => setTimeout(ok, ms));
const K={esc:'\uE00C',tab:'\uE004',enter:'\uE006',left:'\uE012',up:'\uE013',right:'\uE014',down:'\uE015'};
const assert=(ok,message)=>{if(!ok)throw new Error(typeof message==='string'?message:JSON.stringify(message));};
const report={sha256, cases:[], screenshots:[]};
const wrapperDir=await mkdtemp(join(tmpdir(),'forma-workspace-browser-'));
process.once('exit',()=>rmSync(wrapperDir,{recursive:true,force:true}));
process.env.FORMA_WORKSPACE_TEST_BROWSER=process.env.FORMA_BROWSER||'firefox';
process.env.FORMA_BROWSER=join(wrapperDir,'browser');
await writeFile(process.env.FORMA_BROWSER,`#!/usr/bin/env bash
pr=
next=0
for a; do if ((next)); then pr=$a; next=0; fi; if [[ $a == --profile ]]; then next=1; fi; done
cat >>"$pr/user.js" <<'PREF'
user_pref("layout.frame_rate", 60);
user_pref("layout.throttled_frame_rate", 60);
user_pref("dom.min_background_timeout_value", 1);
user_pref("dom.min_background_timeout_value_without_budget_throttling", 1);
PREF
exec "$FORMA_WORKSPACE_TEST_BROWSER" "$@"
`,{mode:0o700});
async function test(label,run){
  try{const observation=await run(); report.cases.push({label,pass:true,observation}); console.log('PASS',label);}
  catch(e){report.cases.push({label,pass:false,error:e.message});console.log('FAIL',label,e.message);}
}
async function shot(b,name,label){
  await b.screenshot(join(out,name+'.png'));
  report.screenshots.push({name,label});
}
function focus(b,selector){
  return b.evaluate(`document.activeElement?.matches(${JSON.stringify(selector)}) ?? false`);
}
function visible(b,selector){
  return b.evaluate(`(() => {
    const node=document.querySelector(${JSON.stringify(selector)});
    if(!node || !node.getClientRects().length || node.closest('[hidden],[inert]')) return false;
    const style=getComputedStyle(node), r=node.getBoundingClientRect();
    return style.visibility!=='hidden' && style.display!=='none' && +style.opacity!==0 && r.width>0 && r.height>0;
  })()`);
}
const count=(b,selector)=>b.evaluate(`document.querySelectorAll(${JSON.stringify(selector)}).length`);
async function layout(b,w,h){
  await b.viewport(w,h); await b.navigate(preview); await wait(70);
  const viewport=await b.evaluate(`({w:innerWidth, scroll:document.documentElement.scrollWidth, h:innerHeight,
    title:document.title})`);
  assert(viewport.w===w && viewport.h===h && viewport.scroll<=w,viewport);
  return viewport;
}
async function box(b,selector){
  return b.evaluate(`(() => {
    const el=document.querySelector(${JSON.stringify(selector)});
    if(!el)return null;
    const r=el.getBoundingClientRect();return {x:r.x,y:r.y,w:r.width,h:r.height,
      offset:getComputedStyle(el).transform, opacity:+getComputedStyle(el).opacity};
  })()`);
}
const delta=(a,b)=>Math.max(...['x','y','w','h'].map(k=>Math.abs(a[k]-b[k])));

/* Stable public UI contract is declared below, not simulated by the tests. */
const state=b=>b.evaluate('window.formaWorkspace.state');
const selector={launch:'[data-launcher]',search:'.launch-search', app:'[data-app=editor]', win:'[data-window=editor]', files:'[data-window=files]',
  overview:'[data-overview]',quick:'[data-quick]', snap:'[data-snap]', pop:'#popover', desk:'#desktop', one:'[data-space="0"]',two:'[data-space="1"]'};
const waitWindows=async b=>{
  const end=Date.now()+4800;
  let previous=null;
  while(Date.now()<end){
    const sample=await b.evaluate(`(() => {
      const nodes=[...document.querySelectorAll('[data-window]:not([hidden])')];
      const visible=nodes.every(el=>{const s=getComputedStyle(el);return s.transform==='none'&&s.translate==='none'&&+s.opacity===1});
      const boxes=nodes.map(el=>{const r=el.getBoundingClientRect();return [r.x,r.y,r.width,r.height]});
      return visible ? JSON.stringify(boxes) : null;
    })()`);
    if(sample!==null&&sample===previous)return;
    previous=sample;
    await wait(35);
  }
  throw Error('Browser window geometry did not reach stable endpoint');
};
const push=async (b,name)=>{await b.click(selector[name]||name);await wait();};
async function arm(b,pattern){
  return b.evaluate(`(() => {
    window.__formaQARaster=[];
    document.addEventListener('click',function hit(e){
      if(!e.target.closest(${JSON.stringify(pattern)}))return;
      document.removeEventListener('click',hit,true);
      let i=0;
      const frame=()=>{
        window.__formaQARaster.push({
          t:performance.now(),
          active:document.getAnimations().filter(a=>a.playState!=='finished'&&a.effect?.target?.matches('#popover,[data-window]')).map(a=>a.effect.getComputedTiming().duration),
          pose:[...document.querySelectorAll('[data-window]:not([hidden])')].map(e=>{
            const r=e.getBoundingClientRect();return [e.dataset.window,r.x,r.y,r.width,r.height];
          })
        });
        if(++i<20)requestAnimationFrame(frame);
      };
      requestAnimationFrame(frame);
    },true);
    return true;
  })()`);
}
const observed=b=>b.evaluate('window.__formaQARaster || []');
const settle=b=>b.evaluate(`Promise.race([
  Promise.all(document.getAnimations().map(a=>a.finished.catch(()=>{}))).then(()=>true),
  new Promise(resolve=>setTimeout(()=>resolve(false),4300))
])`);

const primary=await launch({reduced:true});
report.browser=primary.capabilities.browserName+' '+primary.capabilities.browserVersion;
try{
  await test('Desktop 1440×900, initial studio and one existing window',async()=>{
    const size=await layout(primary,1440,900);
    const s=await state(primary);assert(s.current===0&&s.spaces[0].apps.join(',')==='files',s);return size;
  });
  await test('Launcher search accepts real Cyrillic keys and Enter opens one editor',async()=>{
    await push(primary,'launch');assert(await focus(primary,selector.search),'Launcher search not focused');
    await primary.keys('р','е','д');
    assert(await count(primary,'[data-app]')===1 && await visible(primary,selector.app),'Cyrillic filter did not find only editor');
    await primary.key(K.enter);await wait();
    const s=await state(primary);assert(s.pop===''&&s.spaces[0].active==='editor'&&s.spaces[0].apps.join(',')==='files,editor',s);
    assert(await focus(primary,selector.win),'new app not focused');
    await push(primary,'[data-dock=editor]');
    await waitWindows(primary);
    assert(await count(primary,selector.win)===1,'duplicate already-running editor');
    await shot(primary,'app-open','Редактор открыт поверх файлов; повторный запуск не дублирует окно.');
    return s.spaces[0];
  });
  await test('Layout arrow preview/cancel keeps active layout and restores focus',async()=>{
    await waitWindows(primary);
    const before=await state(primary), pos=await box(primary,selector.win);
    await push(primary,'snap');
    await primary.key(K.right);
    assert(await focus(primary,'[data-preset=main]'),'ArrowRight did not reach 65/35');
    const proposed=await state(primary);
    const untouched=delta(pos,await box(primary,selector.win))<1;
    await primary.key(K.esc);await wait();
    assert(proposed.spaces[0].layout===before.spaces[0].layout,'moving focus applied preset');
    assert(untouched,'moving focus changed window geometry');
    assert(await focus(primary,selector.snap),'Escape did not return to layout button');
    assert(!(await visible(primary,selector.pop)),'layout dialog still visible');
    assert(JSON.stringify((await state(primary)).spaces[0])===JSON.stringify(before.spaces[0]),'Escape committed latent layout state');
    return {selectedPreview:'65/35', applied:false};
  });
  await test('Keyboard applies selected layout; settled geometry does not overlap',async()=>{
    await push(primary,'snap');
    await primary.key(K.right); await primary.key(K.left);
    await primary.key(K.enter);
    await waitWindows(primary);
    const s=await state(primary), l=await box(primary,selector.win),r=await box(primary,selector.files);
    assert(s.spaces[0].layout==='split' && l.x+l.w<=r.x && Math.abs(l.w-r.w)<2 && Math.abs(l.y-r.y)<2 && Math.abs(l.h-r.h)<2,{s,l,r});
    assert(await focus(primary,selector.win),'focus did not return to active window');
    await shot(primary,'app-snap','Раскладка 50 / 50 применена клавишей Enter.');
    report.snap={studio:s.spaces[0], left:l,right:r};
    return {left:l,right:r};
  });
  await test('Cancel a different window’s layout picker does not reorder snapped windows',async()=>{
    const before=(await state(primary)).spaces[0], l=await box(primary,selector.win),r=await box(primary,selector.files);
    await push(primary,'[data-window-snap=files]');
    assert((await state(primary)).pop==='snap','window context picker did not open');
    await primary.key(K.right);await primary.key(K.esc);await wait();
    const after=(await state(primary)).spaces[0];
    assert(JSON.stringify(before)===JSON.stringify(after),{problem:'layout/focus state mutated before commit',before,after});
    assert(delta(l,await box(primary,selector.win))<1&&delta(r,await box(primary,selector.files))<1,'Cancelled preset moved windows');
    return before;
  });
  await test('Overview switches to another workspace and restores both windows and snap',async()=>{
    await push(primary,'overview');
    assert(await focus(primary,selector.one),'current workspace card not focused');
    await primary.key(K.right); await primary.key(K.enter); await waitWindows(primary);
    let s=await state(primary);assert(s.current===1&&await visible(primary,'[data-window=terminal]')&&!(await visible(primary,selector.win)),s);
    await shot(primary,'workspace-away','Стол «Фокус» показывает собственный терминал.');
    await push(primary,'overview'); await primary.key(K.left); await primary.key(K.enter); await waitWindows(primary);
    s=await state(primary);
    assert(s.current===0&&s.spaces[0].layout==='split'&&s.spaces[0].active==='editor'&&s.spaces[0].partner==='files',s);
    const l=await box(primary,selector.win),r=await box(primary,selector.files);
    assert(report.snap&&delta(l,report.snap.left)<1&&delta(r,report.snap.right)<1,{l,r,saved:report.snap});
    assert(await count(primary,selector.win)===1&&await count(primary,selector.files)===1,'duplicate scene windows');
    await shot(primary,'workspace-return','Возврат в «Студию» восстановил оба окна и те же координаты.');
    return {state:s.spaces[0],positionError:Math.max(delta(l,report.snap.left),delta(r,report.snap.right))};
  });
  await test('Quick panel traps keyboard focus; Escape goes back to trigger',async()=>{
    await push(primary,'quick');assert(await focus(primary,'[data-setting=wifi]'),'first setting not focused');
    for(let i=0;i<12;i++){
      await primary.key(K.tab);
      assert(await focus(primary,'#popover *'),'Tab escaped to background after '+(i+1)+' step(s)');
    }
    await primary.key(K.esc); await wait();
    assert(await focus(primary,selector.quick)&&!(await visible(primary,selector.pop)),'Escape did not restore settings trigger');
  });
  await test('Quick settings, dark palette and reduced-motion toggle apply across spaces',async()=>{
    if((await state(primary)).pop)await primary.key(K.esc);
    await push(primary,'quick');
    await primary.click('[data-setting=wifi]');
    await primary.click('[data-setting=dark]');
    await primary.click('[data-tone=iris]');
    await primary.click('[data-setting=motion]');
    assert(!(await state(primary)).reduced,'motion toggle failed to override browser preference');
    await primary.click('[data-setting=motion]');
    let s=await state(primary);
    assert(!s.wifi&&s.dark&&s.tone==='iris'&&s.reduced&&s.pop==='quick',s);
    assert(await primary.evaluate("document.documentElement.dataset.dark==='true' && document.documentElement.dataset.tone==='iris' && document.documentElement.dataset.reduced==='true'"),'root tokens not applied');
    await shot(primary,'quick-dark','Центр управления: тема, палитра и меньше движения.');
    await primary.key(K.esc);await push(primary,'overview');await push(primary,'two');
    s=await state(primary);
    assert(s.current===1&&s.dark&&s.reduced&&s.tone==='iris'&&!s.wifi,s);
    await push(primary,'quick');
    assert(await primary.evaluate("document.querySelector('[data-setting=dark]').getAttribute('aria-pressed')==='true' && document.querySelector('[data-setting=motion]').getAttribute('aria-pressed')==='true'"),'quick settings lost state on re-entry');
  });
  await test('Mobile 390×844: dock/launch, snap and workspace recovery are usable', async()=>{
    const size=await layout(primary,390,844);
    await push(primary,'launch');await push(primary,'app');
    const a=await box(primary,selector.win);assert(a.x>=0&&a.x+a.w<=390&&a.w>130,a);
    await push(primary,'snap');await push(primary,'[data-preset=split]');await waitWindows(primary);
    const left=await box(primary,selector.win),right=await box(primary,selector.files);
    assert(left.x>=0&&left.x+left.w<=right.x&&right.x+right.w<=390,{left,right});
    await push(primary,'overview');await push(primary,'two');await push(primary,'overview');await push(primary,'one');
    await waitWindows(primary);
    const s=await state(primary);assert(s.current===0&&s.spaces[0].layout==='split'&&s.spaces[0].active==='editor',s);
    const available=await primary.evaluate('({client:document.documentElement.clientWidth,scroll:document.documentElement.scrollWidth})');
    assert(available.scroll<=available.client,{size,available});
    await shot(primary,'mobile','390 px: интерфейс сохраняет раскладку и доступные кнопки.');
    return {...size,...available};
  });
  await test('No uncaught errors in the browser',async()=>{
    const errs=primary.events.filter(x=>x.method==='log.entryAdded'&&x.params.level==='error');
    assert(errs.length===0,errs.map(e=>e.params.text));
  });
}finally{await primary.close();}
const reduced=await launch({reduced:true});
try{
  await test('OS prefers-reduced-motion skips transitions, action and focus still work',async()=>{
    await layout(reduced,1440,900);
    assert(await reduced.evaluate("matchMedia('(prefers-reduced-motion: reduce)').matches")&&(await state(reduced)).reduced,'browser reduced preference not honored');
    await push(reduced,'launch');await push(reduced,'app');await push(reduced,'snap');
    await reduced.click('[data-preset=split]');
    const trace=[];
    for(let i=0;i<8;i++){
      trace.push(await reduced.evaluate(`({active:document.getAnimations().filter(a=>a.effect?.target?.matches('#popover,[data-window]')).map(a=>a.playState),
        pose:[...document.querySelectorAll('[data-window]:not([hidden])')].map(e=>{
          const r=e.getBoundingClientRect();return [e.dataset.window,r.x,r.y,r.width,r.height];
        })})`));
      await wait(35);
    }
    assert(trace.length>=3&&!trace.some(x=>x.active.length),'reduced mode still creates actual window/panel animations');
    assert(new Set(trace.map(x=>JSON.stringify(x.pose))).size===1,'reduced mode geometry continues moving');
    assert((await state(reduced)).spaces[0].layout==='split'&&await focus(reduced,selector.win),'reduced mode lost snap/focus');
    return {samples:trace.length,activeAnimations:0};
  });
}finally{await reduced.close();}
const ordinary=await launch();
try{
  await test('Ordinary motion: real click schedules native WAAPI, observed timeline progresses naturally',async()=>{
    await layout(ordinary,1440,900);
    await push(ordinary,'launch');await push(ordinary,'app');await waitWindows(ordinary);
    await push(ordinary,'snap');await arm(ordinary,'[data-preset=split]');
    await ordinary.click('[data-preset=split]');
    await settle(ordinary);await waitWindows(ordinary);
    const trace=await observed(ordinary);
    assert(trace.some(x=>x.active.some(d=>d===225)),'No native 225ms animation observed');
    const poses=new Set(trace.map(x=>JSON.stringify(x.pose))).size;
    assert(poses>=2,'No actual intermediate positions observed');
    return {normalSamples:trace.length, distinctPoses:poses};
  });
}finally{await ordinary.close();}
await writeFile(join(out,'results.json'),JSON.stringify(report,null,2)+'\n');
console.log(`${report.cases.filter(c=>c.pass).length}/${report.cases.length} passed in ${report.browser}; source SHA-256 ${sha256||'remote'}`);
if(report.cases.some(c=>!c.pass)) process.exitCode=1;
