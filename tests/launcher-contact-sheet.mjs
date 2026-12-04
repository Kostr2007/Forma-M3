import { readFile, writeFile } from 'node:fs/promises';
import { join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import { launch } from './bidi.mjs';

const dir=resolve(process.argv[2]||'/tmp/forma-launcher-qa');
const report=JSON.parse(await readFile(join(dir,'results.json'),'utf8'));
const times=[0,33,56,67,100,167,220], pad=t=>String(t).padStart(3,'0');
const launchText=report.hotkey_to_map_observed_ms, ready=report.hotkey_to_index_ready_observed_ms;
const quad=[['right','→ Вправо',334,196],['down','↓ Вниз',24,271],
  ['left','← Влево',24,196],['up','↑ Вверх',24,196]];
const cards=quad.map(([dir,label,x,y])=>{
  const frames=times.map(t=>{
    const f=report.frames[`${dir}-${pad(t)}`];
    return `<figure><div class="tile" style="--dx:${(x-10)*.58}px;--dy:${(y-10)*.58}px"><img alt="" src="${dir}-${pad(t)}.png"></div><figcaption>${t} мс · Δ${Math.round(f.impulse)} px</figcaption></figure>`;
  }).join('');
  return `<h2>${label}</h2><div class="strip">${frames}</div>`;
}).join('');
const page=`<!doctype html><meta charset="utf-8"><title>Forma M3 · Пуск по кадрам</title>
<style>
*{box-sizing:border-box}body{width:1430px;margin:0;padding:24px 39px 28px;background:#edf2e8;color:#172119;font:600 16px system-ui}
.brand{font-size:13px;font-weight:850;letter-spacing:.14em;color:#3b5f25}h1{font-size:43px;letter-spacing:-.055em;line-height:1;margin:7px 0 8px}p{margin:0;color:#415143}h2{font-size:19px;margin:15px 0 7px;letter-spacing:-.02em}
.top{display:grid;grid-template-columns:repeat(3,1fr);gap:12px;margin:15px 0}
.top img{width:100%;height:auto;max-height:250px;object-fit:contain;display:block;background:#d8e6d3;border-radius:20px}
.strip{display:grid;grid-template-columns:repeat(7,1fr);gap:6px}figure{margin:0}figcaption{text-align:center;background:#d9e8d0;border-radius:20px;padding:4px 8px;width:max-content;margin:6px auto 0;color:#283626;font-size:12px}
.tile{position:relative;width:100%;height:51px;overflow:hidden;border-radius:8px;background:#f7faf1}
.tile img{width:388.6px;height:327.7px;max-width:none;position:absolute;left:calc(-1 * var(--dx));top:calc(-1 * var(--dy))}
footer{margin-top:17px;color:#415143;font-size:13px}
</style>
<div class="brand">✦ FORMA M3  /  НАТИВНЫЙ ПРОТОТИП</div>
<h1>Пуск: отклик и контур по кадрам</h1>
<p>Реальные снимки Qt в изолированном Xvfb. Каталог из 10 тестовых приложений; настоящие приложения не запускаются.</p>
<div class="top">
<figure><img alt="Окно до загрузки каталога" src="hotkey-first.png"><figcaption>Окно уже открыто · найдено ~${Math.round(launchText)} мс</figcaption></figure>
<figure><img alt="Поиск терминала кириллицей" src="cyrillic-results.png"><figcaption>Кириллица · каталог готов ~${Math.round(ready)} мс с искусственной задержкой</figcaption></figure>
<figure><img alt="Выделение без движения" src="reduced.png"><figcaption>Меньше движения · выделение остаётся</figcaption></figure>
</div>${cards}
<footer>0 мс = первый шаг деформации, не аппаратный ввод. Δ — максимальное изменение радиуса контура от обычного. Изолированные тайминги не являются замером монитора 180 Гц.</footer>`;
const output=join(dir,'contact-sheet.html');
await writeFile(output,page);
const browser=await launch();
try {
  await browser.viewport(1430,1200);
  await browser.navigate(pathToFileURL(output).href);
  const height=await browser.evaluate('document.body.offsetHeight');
  await browser.viewport(1430,height);
  await browser.screenshot(join(dir,'contact-sheet.png'));
} finally {
  await browser.close();
}
