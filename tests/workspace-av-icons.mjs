import { readFile,mkdir,writeFile } from 'node:fs/promises';
import { createServer } from 'node:http';
import { createHash } from 'node:crypto';
import { join,resolve } from 'node:path';
import { launch } from './workspace-av-bidi.mjs';

const output=resolve(process.argv[2]||'.qa-output/workspace-icons');
await mkdir(output);
const data=Object.fromEntries(await Promise.all(['workspace.html','workspace-sound.js'].map(async name=>[name,await readFile(process.env.FORMA_QA_SOURCE ? join(process.env.FORMA_QA_SOURCE,name) : new URL('../prototype/'+name,import.meta.url))])));
const hashes=Object.fromEntries(Object.entries(data).map(([k,v])=>[k,createHash('sha256').update(v).digest('hex')]));
const server=createServer((req,res)=>{
  const name=req.url.slice(1);
  if(!Object.hasOwn(data,name)){res.statusCode=404;res.end();return;}
  res.writeHead(200,{'Content-Type':name.endsWith('.html')?'text/html; charset=utf-8':'application/javascript; charset=utf-8','Cache-Control':'no-store'});
  res.end(data[name]);
});
await new Promise((ok,no)=>server.once('error',no).listen(0,'127.0.0.1',ok));
const width=1440,height=900;
const wait=ms=>new Promise(r=>setTimeout(r,ms));
const b=await launch({reduced:true});
const rows=[], combinations=new Set();
try{
  await b.viewport(width,height);
  await b.navigate(`http://127.0.0.1:${server.address().port}/workspace.html`);
  await b.activate();
  if(!await b.evaluate("document.visibilityState==='visible' && document.hasFocus()"))throw Error('QA window not active');
  await b.click('[data-quick]');
  // Parse the actual author/computed CSS and composite alpha through the panel
  // layers. Measure solid SVG stroke vs adjacent badge fill, not antialias fringe.
  const snapshot=()=>b.evaluate(`(() => {
    const canvas=document.createElement('canvas'), ctx=canvas.getContext('2d',{willReadFrequently:true});canvas.width=canvas.height=1;
    const rgba=color=>{ctx.clearRect(0,0,1,1);ctx.fillStyle='rgba(0,0,0,0)';ctx.fillStyle=color;ctx.fillRect(0,0,1,1);const c=ctx.getImageData(0,0,1,1).data;return [c[0],c[1],c[2],c[3]/255];};
    const over=(top,bottom)=>top.slice(0,3).map((v,i)=>v*top[3]+bottom[i]*(1-top[3])).concat(1);
    const linear=v=>{const x=v/255;return x<=.04045?x/12.92:Math.pow((x+.055)/1.055,2.4)};
    const light=r=>r.slice(0,3).reduce((sum,x,i)=>sum+linear(x)*[.2126,.7152,.0722][i],0);
    const contrast=(a,b)=>{const levels=[light(a),light(b)].sort((d,e)=>d-e);return (levels[1]+.05)/(levels[0]+.05);};
    const bgcolor=el=>{
      const parents=[];for(let p=el;p&&p instanceof HTMLElement;p=p.parentElement)parents.unshift(p);
      return parents.reduce((old,p)=>over(rgba(getComputedStyle(p).backgroundColor),old),[255,255,255,1]);
    };
    const mode=document.documentElement.dataset.dark==='true'?'dark':'light';
    const tone=document.documentElement.dataset.tone;
    return [...document.querySelectorAll('#popover [data-setting]')].map(button=>{
      const badge=button.querySelector('.app-icon'), bg=bgcolor(badge);
      const shapes=[...badge.querySelectorAll('svg :is(path,circle,rect,line,polyline,polygon,ellipse)')];
      const levels=shapes.map(shape=>{
        const ss=getComputedStyle(shape), rgb=rgba(ss.stroke);
        if(ss.stroke==='none'||rgb[3]===0)return null;
        rgb[3]*=Number(ss.strokeOpacity)*Number(ss.opacity);
        const stroke=over(rgb,bg);
        return {stroke:stroke.map(x=>Math.round(x)),ratio:contrast(stroke,bg)};
      }).filter(Boolean);
      return {id:button.dataset.setting,pressed:button.getAttribute('aria-pressed')==='true',focus:document.activeElement===button,
      focusVisible:button.matches(':focus-visible')||button.hasAttribute('data-key-focus'),
      outline:getComputedStyle(button).outlineStyle, mode,tone,badge:bg.map(x=>Math.round(x)),glyphs:levels,
      min:Math.min(...levels.map(g=>g.ratio))};
    });
  })()`);
  const modes=['light','dark'];
  for(const mode of modes){
    if(mode==='dark')await b.click('[data-setting=dark]');
    for(const tone of ['leaf','iris','clay']){
      await b.click(`button[data-tone=${tone}]`);
      await wait(100);
      for(let polarity=0;polarity<2;polarity++){
        for(let l=0;l<9&&!await b.evaluate("!!document.activeElement?.dataset?.setting");l++)await b.key('\uE004');
        // Each right arrow visits and highlights one setting; every one must
        // be tested with keyboard focus (in addition to inactive peers).
        for(let i=0;i<5;i++){
          await b.key('\uE014');
          const snap=await snapshot();
          if(snap.length!==5||snap.filter(x=>x.focus).length!==1)throw Error('Keyboard could not reach all settings: '+JSON.stringify(snap));
          for(const row of snap){
            const key=[row.mode,row.tone,row.id,row.pressed,row.focus].join('/');
            if(!combinations.has(key)){combinations.add(key);rows.push(row);}
          }
        }
        // Only actual achievable combinations: dark can only be pressed in
        // dark mode, and UI sound uses a trusted pointer in the isolated sink.
        if(polarity===0)for(const id of ['wifi','sound','motion','uisound'])await b.click(`[data-setting=${id}]`);
      }
      await b.screenshot(join(output,`quick-${mode}-${tone}.png`));
    }
  }
}finally{await b.close();await new Promise(ok=>server.close(ok));}
const bad=rows.filter(x=>!x.glyphs.length||x.min<3 ||x.focus&&(!x.focusVisible||x.outline==='none'));
const report={hashes,matrix:rows.length,minContrast:Math.min(...rows.map(x=>x.min)),bad,rows};
await writeFile(join(output,'results.json'),JSON.stringify(report,null,2)+'\n');
console.log(JSON.stringify({matrix:report.matrix, min:report.minContrast,failed:bad.map(({id,pressed,focus,mode,tone,min})=>({id,pressed,focus,mode,tone,min}))}));
if(rows.length!==108||bad.length)process.exitCode=1;
