import { readFile, writeFile } from 'node:fs/promises';
import { join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import { launch } from './bidi.mjs';

const dir=resolve(process.argv[2]||'.qa-output');
const report=JSON.parse(await readFile(join(dir,'results.json'),'utf8'));
const rows=Object.values(report.frames).flat();
if(rows.length!==12)throw new Error('Need 12 captured frames');
const bounds=rows.flatMap(frame=>[frame.panel, ...frame.shape.map(s=>s.rect)]);
const left=Math.floor(Math.min(...bounds.map(r=>r.x)))-25;
const top=Math.floor(Math.min(...bounds.map(r=>r.y)))-24;
const right=Math.ceil(Math.max(...bounds.map(r=>r.x+r.width)))+25;
const bottom=Math.ceil(Math.max(...bounds.map(r=>r.y+r.height)))+24;
const width=right-left,height=bottom-top;
const scale=412/width;
const cards=(name,frames)=>frames.map(f=>`<figure><div class="frame"><img alt="" src="${name}-${String(f.frame).padStart(3,'0')}.png"></div><figcaption>${f.frame} мс</figcaption></figure>`).join('');
const page=`<!doctype html><meta charset="utf-8"><title>Forma M3 · Покадровая проверка</title>
<style>*{box-sizing:border-box}body{width:1360px;margin:0;padding:24px 38px 28px;background:#edf2e8;color:#172119;font:600 16px system-ui}
.brand{font-size:13px;font-weight:850;letter-spacing:.14em;color:#3b5f25}h1{font-size:39px;letter-spacing:-.055em;line-height:1;margin:7px 0 8px}p{margin:0;color:#415143}h2{font-size:21px;margin:20px 0 8px;letter-spacing:-.035em}
.grid{display:grid;grid-template-columns:repeat(3,412px);gap:10px 24px}figure{margin:0}figcaption{text-align:center;background:#d9e8d0;border-radius:20px;padding:4px 10px;width:max-content;margin:6px auto 0;color:#283626}
.frame{position:relative;width:412px;height:${height*scale}px;overflow:hidden;border-radius:19px;background:#1a2e22;box-shadow:0 3px 14px #2530232c}
.frame img{width:${1440*scale}px;height:${900*scale}px;max-width:none;position:absolute;left:${-left*scale}px;top:${-top*scale}px}footer{margin-top:15px;color:#415143;font-size:13px}</style>
<div class="brand">✦ FORMA M3  /  ЛАБОРАТОРИЯ ДВИЖЕНИЯ</div>
<h1>Питание: переход туда и обратно</h1>
<p>Кадры браузерного прототипа. Ноль — начало анимации, а не момент нажатия клавиши.</p>
<h2>01  ·  Питание → Подтверждение</h2><div class="grid">${cards('forward',report.frames.forward)}</div>
<h2>02  ·  Подтверждение → Питание</h2><div class="grid">${cards('reverse',report.frames.reverse)}</div>
<footer>6 контрольных меток в каждую сторону. Не замер кадров системного композитора или монитора.</footer>`;
const output=join(dir,'contact-sheet.html');
await writeFile(output,page);
const browser=await launch();
try {
  await browser.viewport(1360,Math.ceil(height*scale*4+480));
  await browser.navigate(pathToFileURL(output).href);
  const h=await browser.evaluate('document.body.offsetHeight');
  await browser.viewport(1360,h);
  await browser.screenshot(join(dir,'contact-sheet.png'));
} finally {
  await browser.close();
}
