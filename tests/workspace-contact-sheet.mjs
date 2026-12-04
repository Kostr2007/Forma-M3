import { readFile,writeFile } from 'node:fs/promises';
import { join,resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import { launch } from './bidi.mjs';

const dir=resolve(process.argv[2]||'.qa-output/workspace');
const report=JSON.parse(await readFile(join(dir,'results.json'),'utf8'));
if(report.cases.some(x=>!x.pass))throw new Error('Only generate the release contact sheet from passing output');
const panels=report.screenshots.filter(s=>['app-open','app-snap','workspace-away','workspace-return','quick-dark','mobile'].includes(s.name)).map(({name,label},i)=>`
<figure class="${name==='mobile'?'phone':''}">
 <img src="${name}.png" alt="">
 <figcaption><b>${String(i+1).padStart(2,'0')}</b> ${label}</figcaption>
</figure>`).join('');
const page=`<!doctype html><meta charset="utf-8"><title>Forma M3 · Рабочий стол</title>
<style>
*{box-sizing:border-box}body{width:1280px;margin:0;padding:27px 38px 32px;background:#edf2e8;color:#18241a;font:600 16px system-ui}
.brand{font-size:13px;font-weight:850;letter-spacing:.14em;color:#3b5f25}h1{font-size:43px;letter-spacing:-.055em;line-height:1;margin:7px 0 8px}p{margin:0;color:#415143}
main{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:15px;margin-top:18px}figure{padding:10px;margin:0;background:#f8fbf3;border:1px solid #d5e0d0;border-radius:22px;display:grid;place-items:center}
img{display:block;width:100%;height:auto;border-radius:13px;object-fit:contain}
.phone img{width:auto;height:365px;max-width:100%;object-fit:contain}
figcaption{font-size:15px;color:#314333;text-align:center;padding:9px 5px 2px}figcaption b{border-radius:20px;background:#d7e7d0;padding:3px 7px;margin-right:6px;color:#263a27}
footer{margin-top:15px;color:#415143;font-size:13px}
</style>
<div class="brand">✦ FORMA M3  /  ЛАБОРАТОРИЯ РАБОЧЕГО СТОЛА</div>
<h1>Один сеанс, несколько пространств</h1>
<p>Шаги проверены обычным вводом в Zen (Gecko): запуск, привязка, смена пространства и возврат.</p>
<main>${panels}</main>
<footer>Снимки браузерного прототипа. Не захват NixOS и не измерение частоты монитора.</footer>`;
const output=join(dir,'contact-sheet.html');
await writeFile(output,page);
const browser=await launch();
try{
 const width=1280;
 await browser.viewport(width,2200);
 await browser.navigate(pathToFileURL(output).href);
 const h=await browser.evaluate('document.body.offsetHeight');
 await browser.viewport(width,h);
 await browser.screenshot(join(dir,'contact-sheet.png'));
}finally{await browser.close();}
