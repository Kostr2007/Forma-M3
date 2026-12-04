import { mkdir, writeFile } from 'node:fs/promises';
import { resolve, join } from 'node:path';
import { launch } from './bidi.mjs';
import { createHash } from 'node:crypto';
import { readFile } from 'node:fs/promises';

const root = new URL('../', import.meta.url);
const preview = process.env.FORMA_QA_URL || new URL('prototype/index.html', root).href;
const out = resolve(process.argv[2] || './.qa-output');
await mkdir(out, { recursive: true });
const inputs = { left: '\uE012', up:'\uE013', right:'\uE014', down:'\uE015', esc:'\uE00C', enter:'\uE006', tab:'\uE004' };
const marks = [0,33,67,100,167,250];
const pad = n => String(n).padStart(3, '0');
const wait = (ms = 270) => new Promise(ok => setTimeout(ok, ms));
const visible = browser => browser.evaluate("document.querySelector('#sheet').dataset.kind");
const activeIs = (browser,s) => browser.evaluate(`document.activeElement.matches(${JSON.stringify(s)})`);
const power = '[data-open=power]', launcher = '[data-open=launcher]', settings = '[data-open=settings]';
const checks = async (label, run) => {
  try {
    await run();
    report.tests.push({label, status:'PASS'});
    console.log('PASS', label);
  } catch (e) {
    report.tests.push({label,status:'FAIL',why:e.message});
    console.log('FAIL', label, e.message);
  }
};
const assert = (ok, message) => { if (!ok) throw new Error(message); };
const report = { url: preview.startsWith('file:') ? 'local prototype' : preview, tests: [], frames: {} };
if(preview.startsWith('file:')) report.sha256=createHash('sha256').update(await readFile(new URL(preview))).digest('hex');
const frame = (browser, t, reverse, action = 'power') => browser.evaluate(`(() => {
  const shot = window.formaMotion.sample(${t},{ reverse:${reverse}, action:${JSON.stringify(action)} });
  const rect = el => {
    const {x,y,width,height} = el.getBoundingClientRect();
    return {x,y,width,height};
  };
  const backdrop = document.querySelector('#sheet');
  const body = document.querySelector('#sheet-body');
  const carrier=document.querySelector('[data-motion-shape]');
  const focusWinner=document.querySelector('#sheet [data-power="'+${JSON.stringify(action)}+'"]');
  const collisions=[];
  let labelClipped=false;
  if(carrier){
    const c=carrier.getBoundingClientRect();
    const label=carrier.querySelector('span');
    if(label && +getComputedStyle(label).opacity>.13){
      const range=document.createRange();
      range.selectNodeContents(label);
      const r=range.getBoundingClientRect();
      labelClipped=r.right>c.right+2 || r.bottom>c.bottom+2 || r.left<c.left-2 || r.top<c.top-2;
    }
    for(const el of backdrop.querySelectorAll('h2, #sheet-body > p, .actions button, .grid .tile')){
      if(el===focusWinner) continue; // Its static paint is replaced by the carrier.
      const r=el.getBoundingClientRect();
      let opacity=1;
      for(let node=el;node && node!==backdrop;node=node.parentElement){
        const style=getComputedStyle(node);
        opacity*=Number(style.opacity);
        if(style.visibility==='hidden'||style.display==='none')opacity=0;
      }
      const dx=Math.min(r.right,c.right)-Math.max(r.left,c.left), dy=Math.min(r.bottom,c.bottom)-Math.max(r.top,c.top);
      if(dx>2 && dy>2 && opacity>.15)collisions.push({title:el.textContent.trim(),x:Math.round(dx),y:Math.round(dy),opacity});
    }
  }
  return {
    ...shot, collisions,labelClipped,
    carriers:carrier ? {inert:carrier.getAttribute('aria-hidden')==='true' && getComputedStyle(carrier).pointerEvents==='none', count:document.querySelectorAll('[data-motion-shape]').length} : null,
    panel: rect(backdrop),
    body: rect(body),
    shape: [...document.querySelectorAll('[data-motion-shape], .motion-shape, .shape-bridge')].filter(el=>el.getClientRects().length).map(el=>({
      rect:rect(el), opacity:Number(getComputedStyle(el).opacity), radius:getComputedStyle(el).borderRadius
    })),
    focusable: [...backdrop.querySelectorAll('button:not([disabled])')].filter(el=>!el.closest('[inert], [hidden], [aria-hidden=true]')).map(el=>el.textContent.trim()).filter(Boolean),
    documentWidth:document.documentElement.scrollWidth,
    clipped: body.scrollWidth > body.clientWidth,
    title:getComputedStyle(body).opacity
  };
})()`);
const confirm = async browser => {
  await browser.click(power);
  await wait();
  await browser.click('[data-power=power]');
};
const closeEvent = async browser => {
  while (await visible(browser)) { await browser.key(inputs.esc); await wait(); }
};
const viewportCheck = async (browser,width,height) => {
  await browser.viewport(width,height);
  await browser.navigate(preview);
  assert(await browser.evaluate(`innerWidth === ${width} && document.documentElement.scrollWidth <= ${width}`), 'initial horizontal overflow');
};
const main = await launch();
try {
  report.browser = main.capabilities.browserName + ' ' + main.capabilities.browserVersion;
  await checks('1440×900 desktop viewport',()=>viewportCheck(main,1440,900));
  await checks('Launcher opens, search receives focus, real keys filter results', async () => {
    await main.click(launcher);
    assert(await activeIs(main,'.search'),'search not focused');
    await main.keys('ф','а','й','л');
    assert(await main.evaluate("document.querySelectorAll('#results .tile').length === 1 && document.querySelector('#results .tile').dataset.app === 'folder'"),'results do not filter to Files');
    await main.key(inputs.esc);
    assert(await activeIs(main,launcher),'launcher opener did not regain focus');
  });
  await checks('Power grid arrows, one focus contour contains icon and label', async () => {
    await closeEvent(main);
    await main.click(power);
    await wait();
    assert(await activeIs(main,'[data-power=power]'),'initial tile not focused');
    const order = [[inputs.right,'restart'],[inputs.down,'lock'],[inputs.left,'sleep'],[inputs.up,'power']];
    report.arrowContour = [];
    for (const [key,expected] of order) {
      await main.key(key);
      assert(await activeIs(main,`[data-power=${expected}]`),'arrow did not focus '+expected);
      const focus = await main.evaluate(`(() => {
        const a=document.activeElement;
        const motion=a.getAnimations().find(x=>x.effect?.getKeyframes().some(f=>f.borderRadius));
        if(motion){motion.pause();motion.currentTime=0;}
        const r=a.getBoundingClientRect(), style=getComputedStyle(a);
        const box = el => {const t=el.getBoundingClientRect();return t.left>=r.left && t.right<=r.right && t.top>=r.top && t.bottom<=r.bottom};
        return {contains:[...a.children].slice(0,2).every(box),outline:style.outlineWidth,line:style.outlineStyle,
         accent:style.backgroundColor===getComputedStyle(document.querySelector('.dock .launcher')).backgroundColor,
         radii:['TopLeft','TopRight','BottomRight','BottomLeft'].map(c=>parseFloat(style['border'+c+'Radius']))}
      })()`);
      report.arrowContour.push({tile:expected,...focus});
      assert(focus.contains && focus.accent && focus.line!=='none' && parseFloat(focus.outline)>=2,'contour not visible or does not bound icon and label '+JSON.stringify(focus));
    }
    const expectedRadii = [[20,32,32,20],[20,20,32,32],[32,20,20,32],[32,32,20,20]];
    assert(report.arrowContour.every((r,i)=>r.radii.every((px,j)=>Math.abs(px-expectedRadii[i][j])<.3)),'corner impulse differs between axes '+JSON.stringify(report.arrowContour));
    await main.key(inputs.esc);
  });
  await checks('Confirm opens via Enter, focused Back; Escape returns to selected tile', async () => {
    await closeEvent(main);
    await main.click(power); await wait();
    await main.key(inputs.right); await main.key(inputs.enter);
    assert(await visible(main)==='confirm','no confirmation');
    assert(await activeIs(main,'.actions [data-act=back]'),'default focus is not Back');
    const prevented = await main.evaluate(`!document.activeElement.dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',repeat:true,bubbles:true,cancelable:true}))`);
    assert(prevented,'repeat Enter not blocked');
    await main.key(inputs.esc);
    assert(await visible(main)==='power' && await activeIs(main,'[data-power=restart]'),'did not restore selected tile');
    await main.key(inputs.esc);
    assert(await activeIs(main,power),'power dock button did not regain focus');
  });
  await checks('Click Back then confirm only produces demo toast', async () => {
    await closeEvent(main);
    await confirm(main); await wait();
    await main.click('.actions [data-act=back]');
    assert(await visible(main)==='power','Back click did not restore power');
    await wait(); await main.click('[data-power=power]'); await wait();
    await main.click('.actions [data-act=confirm]');
    assert(await main.evaluate("!document.querySelector('#toast').hidden && document.querySelector('#toast').textContent.includes('демонстрация')"),'demo response missing');
    await closeEvent(main);
  });
  await checks('Quick settings toggled without closing; color and dark mode change', async () => {
    await closeEvent(main);
    await main.click(settings); await wait();
    const wifi = '[data-toggle=wifi]';
    const pressed = () => main.evaluate(`document.querySelector('${wifi}').getAttribute('aria-pressed')`);
    const old = await pressed();
    await main.click(wifi);
    assert(await pressed()!==old && await visible(main)==='settings','toggle state or panel unexpected');
    const accent = () => main.evaluate("getComputedStyle(document.documentElement).getPropertyValue('--accent').trim()");
    const oldAccent=await accent();
    await main.click('[data-tone=rose]');
    assert(await accent()!==oldAccent,'accent did not recolor');
    await main.click('#dark'); assert(await main.evaluate("document.documentElement.dataset.dark==='true'"),'dark theme did not activate');
    await main.click('#dark'); await main.click('[data-tone=leaf]'); await closeEvent(main);
  });

  for (const reverse of [false,true]) await checks(`${reverse?'Reverse':'Forward'} deterministic 6 frames`, async () => {
    await main.navigate(preview);
    const dir = reverse ? 'reverse' : 'forward';
    report.frames[dir] = [];
    for (const t of marks) {
      const row = await frame(main,t,reverse);
      assert(row.documentWidth<=1440 && !row.clipped, 'clipped horizontal geometry at '+t);
      assert(row.opacity>=0 && row.opacity<=1,'alpha outside bounds at '+t);
      report.frames[dir].push(row);
      await main.screenshot(join(out,`${dir}-${pad(t)}.png`));
    }
    const rows = report.frames[dir];
    assert(rows[0].opacity>=.5,'no clear first-frame response');
    assert(rows[5].opacity===1,'destination does not settle opaque');
    assert(rows.slice(1).every((r,i)=>r.opacity+.005>=rows[i].opacity),'alpha reverses or flashes');
    assert(rows[5].focusable.length > 0,'destination is not interactive');
    assert(rows[0].carriers?.count===1 && rows[0].carriers.inert,'first frame is not one inert shared shape');
    assert(!rows[5].carriers,'duplicate shared shape remains after finish');
    const start=rows[0].shape[0].rect;
    assert(reverse ? start.width<75 : start.width>150,'source-anchored first frame absent');
    assert(rows[2].shape[0].rect.width!==start.width,'shape does not evolve spatially');
  });
  await checks('Real UI: rapid reverse retains motion geometry', async () => {
    await main.navigate(preview); await confirm(main);
    const motionRead = "document.querySelector('[data-motion-shape], .motion-shape, .shape-bridge')?.getBoundingClientRect() ?? document.querySelector('#sheet-body').getBoundingClientRect()";
    const snap = await main.evaluate(`(() => {
      const read=()=>{const {x,y,width,height}=${motionRead}; return [x,y,width,height]};
      const el=document.querySelector('#sheet-body');
      const running=document.getAnimations().filter(a=>a.playState!=='finished');
      if(!running.length)throw Error('No active transition');
      for(const a of running){a.pause();a.currentTime=67}
      const prev=read(), alpha=+getComputedStyle(el).opacity;
      document.querySelector('.actions [data-act=back]').click();
      const next = read(), nextAlpha=+getComputedStyle(el).opacity;
      return {delta:prev.map((n,i)=>next[i]-n),alpha,nextAlpha}
    })()`);
    report.rapidReverse = snap;
    assert(Math.max(...snap.delta.map(Math.abs))<=1 && Math.abs(snap.alpha-snap.nextAlpha)<=.14,'visible position/opacity jumped at reversal '+JSON.stringify(snap));
  });
  await checks('Mobile 390×844: large enough hit areas and reachable Back', async () => {
    await viewportCheck(main,390,844);
    await confirm(main); await wait();
    const measure = await main.evaluate(`(() => {
      const b=document.querySelector('.actions [data-act=back]');
      const r=b.getBoundingClientRect();
      return { width:document.documentElement.scrollWidth, target:r.height, accessible:b.contains(document.elementFromPoint(r.x+r.width/2,r.y+r.height/2)) };
    })()`);
    assert(measure.width<=390 && measure.target>=40 && measure.accessible,'mobile fit, target or Back '+JSON.stringify(measure));
    await main.screenshot(join(out,'mobile.png'));
    await main.click('.actions [data-act=back]');
    assert(await visible(main)==='power','mobile Back click did not restore power');
  });
  for(const [w,h] of [[1440,900],[390,844]]) await checks(`No carrier obscures unrelated live content, 4 actions × 2 directions × 6 frames, ${w}px`,async()=>{
    await viewportCheck(main,w,h);
    const found=[];
    for(const action of ['power','restart','sleep','lock']) for(const reverse of [false,true]) for(const t of marks){
      const f=await frame(main,t,reverse,action);
      if(f.collisions.length||f.labelClipped)found.push({action,reverse,t,collisions:f.collisions,labelClipped:f.labelClipped});
    }
    report['collisions'+w]=found;
    assert(!found.length,found.length+' overlapping frames, first: '+JSON.stringify(found[0]));
  });
  await checks('No uncaught browser script errors',async () => {
    const errors = main.events.filter(x=>x.method==='log.entryAdded' && x.params.level==='error');
    assert(!errors.length,errors.map(x=>x.params.text).join('; '));
  });
} finally { await main.close(); }

const reduced = await launch({reduced:true});
try {
  await checks('OS reduced motion produces settled first frame', async () => {
    await viewportCheck(reduced,1440,900);
    const r=await frame(reduced,0,false);
    assert(r.reduced && r.opacity===1 && /^(none|0px(?: 0px)?)$/.test(r.translate),'prefers-reduced-motion does not suppress geometry: '+JSON.stringify(r));
    await reduced.screenshot(join(out,'reduced.png'));
  });
} finally { await reduced.close(); }
await writeFile(join(out,'results.json'),JSON.stringify(report,null,2)+'\n');
console.log(`${report.tests.filter(x=>x.status==='PASS').length}/${report.tests.length} tests passed in ${report.browser}`);
if (report.tests.some(x=>x.status==='FAIL')) process.exitCode=1;
