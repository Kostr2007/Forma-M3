import { readFile,mkdir,writeFile } from 'node:fs/promises';
import { createServer } from 'node:http';
import { createHash } from 'node:crypto';
import { resolve,join } from 'node:path';
import { launch } from './workspace-av-bidi.mjs';

const data=Object.fromEntries(await Promise.all(['workspace.html','workspace-sound.js'].map(async name=>[name,await readFile(new URL('../prototype/'+name,import.meta.url))])));
const out=resolve(process.argv[2]||'.qa-output/workspace-av');
await mkdir(out);
const report={hashes:Object.fromEntries(Object.entries(data).map(([k,v])=>[k,createHash('sha256').update(v).digest('hex')])),cases:[],captures:[]};
const server=createServer((req,res)=>{
  const name=req.url.slice(1);
  if(!Object.hasOwn(data,name)){res.writeHead(404);res.end();return;}
  res.writeHead(200,{'Content-Type':name.endsWith('.html')?'text/html; charset=utf-8':'application/javascript; charset=utf-8','Cache-Control':'no-store'});
  res.end(data[name]);
});
await new Promise((ok,no)=>server.once('error',no).listen(0,'127.0.0.1',ok));
const page=`http://127.0.0.1:${server.address().port}/workspace.html`;
const pause=ms=>new Promise(r=>setTimeout(r,ms));
const qdata=(str)=>JSON.stringify(str);
const assert=(x,detail)=>{if(!x)throw Error(typeof detail==='string'?detail:JSON.stringify(detail));};
const state=b=>b.evaluate('window.formaWorkspace.state');
const sound=b=>b.evaluate(`({ ...window.__formaAVQA.events, enabled:window.FormaSound?.enabled, visible:document.visibilityState,
  contexts:window.__formaAVQA.ctxs.map(x=>({state:x.state,time:x.currentTime})) })`);
const cueSpecs={panel:{frames:3648,peak:.087005615234375,pcm:'48689c53'},snap:{frames:3192,peak:.115997314453125,pcm:'10907e5b'},space:{frames:6096,peak:.100982666015625,pcm:'f5145a81'}};
const cue=(snapshot,name)=>snapshot.starts.filter(x=>{const y=cueSpecs[name];return x.frames===y.frames&&x.rate===24000&&x.pcm===y.pcm&&Math.abs(x.peak-y.peak)<1e-7;});
const rect=(b,sel)=>b.evaluate(`(() => {const e=document.querySelector(${qdata(sel)});if(!e)return null;const r=e.getBoundingClientRect();return [r.x,r.y,r.width,r.height]})()`);
const gap=(a,b)=>Math.max(...a.map((x,i)=>Math.abs(x-b[i])));
const esc='\uE00C', right='\uE014', alt='\uE00A', enter='\uE006';
const quick='[data-quick]', audio='[data-setting=uisound]', editor='[data-window=editor]', files='[data-window=files]';
const later=(ms=335)=>pause(ms);
async function audioRunning(b){
  const limit=Date.now()+2400;
  while(Date.now()<limit){
    const s=await sound(b);
    if(s.contexts.some(c=>c.state==='running'&&c.time>.02)) return s;
    await pause(40);
  }
  throw Error('Null-sink AudioContext did not begin running '+JSON.stringify(await sound(b)));
}
async function test(label,fn){
  try{const observation=await fn();report.cases.push({label,pass:true,observation});console.log('PASS',label);}
  catch(e){report.cases.push({label,pass:false,error:e.message});console.log('FAIL',label,e.message);}
}
async function capture(b,name){
  await b.screenshot(join(out,name+'.png'));report.captures.push(name);
}
/**
 * Passive WebAudio spy. Calls real WebAudio in a muted QA profile/private
 * endpoints. Records real sources and actual buffer data, never alters samples.
 */
function preload(){
  const ev={contextsCreated:0,starts:[],stops:[],targets:[],connections:[],trusted:[],ended:[]};
  const ctxs=[];
  const now=()=>performance.now();
  function patch(proto,name,after){
    const orig=proto?.[name];
    if(typeof orig!=='function')return;
    Object.defineProperty(proto,name,{configurable:true,writable:true,value:function(...args){
      const ret=Reflect.apply(orig,this,args);
      after(this,args);
      return ret;
    }});
  }
  for(const name of ['AudioContext','webkitAudioContext']){
    const Cls=window[name];
    if(typeof Cls!=='function')continue;
    window[name]=new Proxy(Cls,{construct(base,args,target){
      const ctx=Reflect.construct(base,args,target);
      ctxs.push(ctx);ev.contextsCreated++;
      return ctx;
    }});
  }
  patch(window.AudioNode?.prototype,'connect',(node,args)=>{
    const dest=args[0];
    ev.connections.push({node:node.constructor.name,dest:dest?.constructor.name,t:now()});
  });
  patch(window.AudioParam?.prototype,'setTargetAtTime',(node,args)=>ev.targets.push({gain:args[0],when:args[1],tau:args[2],t:now()}));
  patch(window.AudioBufferSourceNode?.prototype,'start',(node,args)=>{
    const buffer=node.buffer,x=buffer?.getChannelData(0);
    let peak=0, f=0x811c9dc5;if(x)for(const y of x){
      peak=Math.max(peak,Math.abs(y));const v=Math.round(y*32768);
      f=Math.imul(f^(v&255),0x01000193);f=Math.imul(f^((v>>8)&255),0x01000193);
    }
    ev.starts.push({frames:buffer?.length,rate:buffer?.sampleRate,peak,pcm:(f>>>0).toString(16),first:x?.[0],last:x?.at(-1),t:now()});
    const id=ev.starts.length;node.addEventListener('ended',()=>ev.ended.push({id,t:now()}),{once:true});
  });
  patch(window.AudioBufferSourceNode?.prototype,'stop',(node,args)=>ev.stops.push({t:now(),at:args[0]}));
  document.addEventListener('click',e=>{
    const button=e.target.closest('button');
    if(button)ev.trusted.push({trusted:e.isTrusted,activation:navigator.userActivation?.isActive,setting:button.dataset.setting,t:now()});
  },true);
  window.__formaAVQA={events:ev,ctxs};
}
async function browser(reduced){
  const b=await launch({reduced});
  try{
    await b.preload(preload.toString());
    await b.viewport(1440,900);
    await b.navigate(page);
    await b.activate();
    const env=await b.evaluate("({visibility:document.visibilityState,focus:document.hasFocus(),reduced:matchMedia('(prefers-reduced-motion: reduce)').matches,audio:typeof window.FormaSound,hasSpy:!!window.__formaAVQA})");
    assert(env.visibility==='visible'&&env.focus&&env.reduced===reduced&&env.audio==='object'&&env.hasSpy,env);
    return b;
  }catch(e){await b.close();throw e;}
}
async function arm(b,selector){
  return b.evaluate(`(() => {
    window.__formaMotionQA=[];
    const coords=r=>[r.x,r.y,r.width,r.height];
    document.addEventListener('click',function hit(e){
      const candidate=e.target.closest(${qdata(selector)});if(!candidate)return;
      document.removeEventListener('click',hit,true);
      const miniature=candidate.querySelector('.mini,.app-icon');
      const m=(miniature||candidate).getBoundingClientRect();
      const source=candidate.dataset.space!==undefined?[m.x+m.width*.18,m.y+m.height*.72,m.width*.64,7]
        : candidate.dataset.app||candidate.dataset.dock||candidate.dataset.overviewApp ? [m.x+m.width*.22,m.y+m.height*.79,m.width*.56,3]
        : [m.x+m.width*(candidate.dataset.preset==='main'?.65:.5)-1.5,m.y+8,3,Math.max(12,m.height-16)];
      const t0=performance.now();
      let n=0;
      const sample=()=>{
        const c=document.querySelector('#motion-mark'),s=getComputedStyle(c),r=c.getBoundingClientRect();
        const active=!c.hidden&&r.width>0&&r.height>0;
        const windowSet=[...document.querySelectorAll('#windows [data-window]:not([hidden])')];
        const ws=window.formaWorkspace.state;
        window.__formaMotionQA.push({t:performance.now()-t0,source,trusted:e.isTrusted,mark:active?coords(r):null,
          kind:c.dataset.motionKind,aria:c.getAttribute('aria-hidden'),pointer:s.pointerEvents,text:c.textContent,
          shapeCount:document.querySelectorAll('#motion-mark').length,
          state:ws.current,layout:ws.spaces[ws.current].layout,
          windows:windowSet.map(x=>({id:x.dataset.window,opacity:+getComputedStyle(x).opacity||0,aria:x.getAttribute('aria-hidden'),
          translate:getComputedStyle(x).translate,anim:x.getAnimations().map(a=>a.effect.getTiming().duration),rect:coords(x.getBoundingClientRect())}))});
      };
      queueMicrotask(sample);
      const next=()=>{sample();if(++n<24)requestAnimationFrame(next);};requestAnimationFrame(next);
    },true);return true;
  })()`);
}
const motion=b=>b.evaluate('window.__formaMotionQA||[]');
function assertTrajectory(seq,kind){
  const frames=seq.filter(x=>x.mark&&x.kind===kind);
  assert(seq.length>=7&&frames.length>=3,seq);
  assert(frames.every(x=>x.aria==='true'&&x.shapeCount===1&&x.pointer==='none'&&!x.text),frames);
  assert(frames[0].trusted&&gap(frames[0].mark,frames[0].source)<=7,{badAnchor:frames[0]});
  assert(new Set(frames.map(x=>x.mark.map(Math.round).join(','))).size>=3,frames);
  assert(!seq.at(-1).mark,{lingering:seq.at(-1)});
  assert(seq.at(-1).t<=475,{backgroundPlayback:seq.at(-1)});
  return {first:frames[0],last:frames.at(-1),activeSamples:frames.length,endedBy:seq.find((x,i)=>i>0&&!x.mark)?.t};
}
async function waitNoMark(b){
  const end=Date.now()+1400;
  while(Date.now()<end){
    if(await b.evaluate("document.querySelector('#motion-mark').hidden"))return;
    await pause(24);
  }
  throw Error('A carrier stuck on desktop');
}

let b;
try{
  b=await browser(false);
  report.browser=b.capabilities.browserName+' '+b.capabilities.browserVersion;
  await test('Startup and off-mode create no AudioContext, no starts, no gain route',async()=>{
    assert((await sound(b)).contextsCreated===0,'startup initialized WebAudio');
    await b.click(quick);
    // Script click under live user activation remains synthetic; never grant consent.
    await b.evaluate(`document.querySelector(${qdata(audio)}).click()`);
    assert(!(await sound(b)).enabled&&(await sound(b)).contextsCreated===0,'untrusted toggle enabled WebAudio');
    await b.key(esc); await b.click('[data-launcher]');await arm(b,'[data-app=editor]');
    await b.click('[data-app=editor]');await pause(112);await capture(b,'launch-live');await later();
    const entry=await motion(b), launch=assertTrajectory(entry,'launch');
    assert(launch.first.windows.some(w=>w.id==='editor'&&w.opacity===1&&w.anim.includes(208)),launch);
    assert(new Set(entry.flatMap(s=>s.windows.filter(x=>x.id==='editor').map(x=>x.rect.slice(0,2).map(Math.round).join(',')))).size>=3,entry);
    report.launchMotion=launch;
    await b.click('[data-snap]');await arm(b,'[data-preset=split]');
    await b.click('[data-preset=split]');
    await pause(225);await capture(b,'snap-live');
    await later();
    const state=await sound(b);
    assert(state.contextsCreated===0&&!state.starts.length&&!state.connections.length,state);
    return state.contextsCreated;
  });
  await test('Snap leaves miniature, animates one inaccessible empty carrier and reaches split',async()=>{
    const report=assertTrajectory(await motion(b),'snap');
    assert(report.first.layout==='split','semantic commit was delayed');
    const [l,r]=await Promise.all([rect(b,editor),rect(b,files)]);
    assert(l[0]+l[2]<=r[0]&&Math.abs(l[2]-r[2])<2,{l,r});
    return {...report,positions:[l,r]};
  });
  await test('Desk change anchors to miniature, never ghosts labels; exact return',async()=>{
    const saved=[await rect(b,editor),await rect(b,files)];
    await b.click('[data-overview]');await arm(b,'[data-space="1"]');await b.click('[data-space="1"]');
    await pause(112);await capture(b,'space-live');
    await later();
    const seq=await motion(b), result=assertTrajectory(seq,'space');
    assert(seq.slice(seq.indexOf(result.first)).every(q=>q.state===1&&q.windows.length===1&&q.windows[0].id==='terminal'&&q.windows[0].opacity>=.99),seq);
    await b.click('[data-overview]');await b.click('[data-space="0"]');await later();
    const endpoint=[await rect(b,editor),await rect(b,files)], delta=Math.max(gap(saved[0],endpoint[0]),gap(saved[1],endpoint[1]));
    assert((await state(b)).current===0&&delta<=.1,{end:endpoint,saved,delta});
    return {...result,positionErrorPx:delta};
  });
  await test('Rapid desk A→B→A cancels carrier without stale scene',async()=>{
    if((await state(b)).current!==0){await b.keyChord(alt,'1');await waitNoMark(b);}
    await b.keyChord(alt,'2');
    const inFlight=await b.evaluate("({active:!document.querySelector('#motion-mark').hidden,cur:formaWorkspace.state.current})");
    assert(inFlight.active&&inFlight.cur===1,inFlight);
    await b.keyChord(alt,'1');
    assert((await state(b)).current===0,'return shortkey not committed immediately');
    await waitNoMark(b);await later();
    const now=await state(b);
    assert(now.spaces[0].layout==='split'&&now.spaces[0].apps.join(',')==='files,editor'&&now.pop==='',now);
    assert(await b.evaluate("document.querySelectorAll('#motion-mark').length===1 && document.querySelectorAll('#windows [data-window]').length===2"),'duplicate scene after cancellation');
    return now.current;
  });
  await test('Trusted opt-in, real WebAudio context/graph, three distinct quiet committed cues',async()=>{
    if((await state(b)).pop)await b.key(esc);
    await b.click(quick);await b.click(audio);
    const consent=await sound(b), click=consent.trusted.findLast(x=>x.setting==='uisound');
    assert(consent.enabled&&consent.contextsCreated===1&&click.trusted&&click.activation&&consent.starts.length===0,consent);
    assert(consent.connections.some(x=>x.node==='GainNode'&&x.dest==='AudioDestinationNode'),consent);
    await b.key(esc); await audioRunning(b);
    await b.click('[data-snap]'); await later();
    const panel=await sound(b);assert(cue(panel,'panel').length===1,panel);
    await b.key(right);await later();
    assert((await sound(b)).starts.length===panel.starts.length,'arrow preview made sound');
    await b.click('[data-preset=main]'); await later();
    const snapped=await sound(b);assert(cue(snapped,'snap').length===1,snapped);
    await b.keyChord(alt,'2');await later();
    const switched=await sound(b);assert(cue(switched,'space').length===1,switched);
    assert(switched.starts.length===3&&switched.starts.every(x=>x.rate===24000&&x.peak>0&&x.peak<=.13&&x.first===0&&x.last===0),switched);
    return switched.starts;
  });
  await test('Rapid repeat is not queued, no typing/hover/confirmation-cancel noise',async()=>{
    const initial=await sound(b);
    await b.keyChord(alt,'1');
    await b.keyChord(alt,'2');
    await b.keyChord(alt,'1');
    await later(400);
    const bursts=await sound(b);
    assert(bursts.starts.length===initial.starts.length+1,bursts);
    await b.click('[data-launcher]'); await later();
    const panel=await sound(b);assert(panel.starts.length===bursts.starts.length+1,panel);
    await b.keys('н','е','т');await b.key(esc);await later();
    assert((await sound(b)).starts.length===panel.starts.length,'typing/Escape made sound');
    assert((await state(b)).current===0,'rapid desk sequence logical state lost');
    return {burstStarts:bursts.starts.length-initial.starts.length};
  });
  await test('Mute while cue is live, stops voice and never queues later output',async()=>{
    await b.click(quick);
    const first=await sound(b);
    await b.click(audio);await later();
    const off=await sound(b);
    assert(!off.enabled&&off.contextsCreated===1&&off.targets.at(-1).gain===0,off);
    assert(off.stops.length>first.stops.length,'active source was not stopped during opt-out');
    await b.key(esc);await b.keyChord(alt,'2');await later();
    const silent=await sound(b);
    assert(silent.starts.length===off.starts.length&&silent.contextsCreated===1,silent);
    return {gain:off.targets.at(-1).gain,voicesStopped:off.stops.length};
  });
  await test('Explicit popover exit immediately restores focus and retires only an inert empty shell',async()=>{
    if((await state(b)).pop)await b.key(esc);
    await b.click('[data-launcher]');await later();
    await b.key(esc);
    const pose=await b.evaluate(`(() => {const e=document.querySelector('#popover');return {logical:formaWorkspace.state.pop,hidden:e.hidden,
      attrs:[e.inert,e.getAttribute('aria-hidden')],text:e.textContent,children:e.children.length,focused:document.activeElement?.hasAttribute('data-launcher'),
      times:e.getAnimations().map(a=>a.effect.getTiming().duration)};})()`);
    assert(pose.logical===''&&pose.attrs[0]&&pose.attrs[1]==='true'&&pose.text===''&&pose.children===0&&pose.focused,pose);
    assert(!pose.hidden&&pose.times.includes(144),pose);
    await later(235);
    assert(await b.evaluate("document.querySelector('#popover').hidden&&document.querySelector('#popover').getAnimations().length===0"),'lingering exit overlay');
    return pose;
  });
  await test('Rapid window close removes editor carrier and restores an existing window',async()=>{
    if((await state(b)).current!==0){await b.keyChord(alt,'1');await waitNoMark(b);await later();}
    if(await b.evaluate(`!!document.querySelector(${qdata(editor)})`))await b.click('[data-close-window=editor]');
    await later();
    await b.click('[data-dock=editor]');
    const early=await b.evaluate("({moving:document.querySelector('#motion-mark').dataset.motionKind==='launch',cur:formaWorkspace.state.current})");
    assert(early.moving&&early.cur===0,early);
    await b.click('[data-close-window=editor]');
    const closed=await b.evaluate(`({mark:document.querySelector('#motion-mark').hidden,exists:!!document.querySelector('[data-window=editor]'),
     focus:document.activeElement.dataset.window,apps:formaWorkspace.state.spaces[0].apps})`);
    assert(closed.mark&&!closed.exists&&closed.focus==='files'&&closed.apps.join(',')==='files',closed);
    return closed;
  });
  await test('No uncaught errors',async()=>{
    const errors=b.events.filter(x=>x.method==='log.entryAdded'&&x.params.level==='error'&&x.params.source&&!x.params.text.includes('/favicon.ico'));
    assert(errors.length===0,errors.map(e=>e.params.text));
  });
}finally{await b?.close();}
let reduced;
try{
  reduced=await browser(true);
  await test('OS reduced motion has no marker or moving geometry; sound consent remains independent',async()=>{
    assert((await state(reduced)).reduced,'OS reduced preference not honored');
    await reduced.click(quick); await reduced.click(audio); await reduced.key(esc);await audioRunning(reduced);
    await reduced.click('[data-launcher]');await arm(reduced,'[data-app=editor]');await reduced.click('[data-app=editor]');await later();
    assert((await motion(reduced)).filter(x=>x.windows.some(y=>y.id==='editor')).every(x=>!x.mark&&!x.windows.some(w=>w.anim.length)),
           'reduced app launch created an overlay/motion');
    await reduced.click('[data-snap]');await later();
    await arm(reduced,'[data-preset=split]');await reduced.click('[data-preset=split]');await later();
    const actual=await motion(reduced);
    assert(actual.length>=3&&actual.every(q=>q.mark===null&&q.windows.every(w=>w.opacity===1)),actual);
    assert(await reduced.evaluate("document.getAnimations().filter(a=>a.effect.target.matches('#popover,#motion-mark,[data-window]')).length===0"),'actual reduced animations scheduled');
    const a=await sound(reduced);assert(a.enabled&&cue(a,'snap').length===1,a);
    await capture(reduced,'reduced-snap');
    return {samples:actual.length,snapSounds:cue(a,'snap').length};
  });
}finally{await reduced?.close();await new Promise(r=>server.close(r));}
await writeFile(join(out,'results.json'),JSON.stringify(report,null,2)+'\n');
console.log(`${report.cases.filter(c=>c.pass).length}/${report.cases.length} passed in ${report.browser}`);
if(report.cases.some(x=>!x.pass))process.exitCode=1;
