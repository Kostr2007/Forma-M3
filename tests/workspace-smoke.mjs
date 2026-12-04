import { strict as assert } from 'node:assert';
import { launch } from './bidi.mjs';

const url = process.env.FORMA_WORKSPACE_URL || new URL('../prototype/workspace.html', import.meta.url).href;
const esc = '\uE00C', tab = '\uE004';
const b = await launch({reduced:true});
const state = () => b.evaluate('window.formaWorkspace.state');
const geometry = () => b.evaluate(`[...document.querySelectorAll('[data-window]:not([hidden])')]
 .map(e=>[e.dataset.window,e.offsetLeft,e.offsetTop,e.offsetWidth,e.offsetHeight]).sort()`);
const active = s => b.evaluate(`document.activeElement.matches(${JSON.stringify(s)})`);
async function layout(width,height) {
  await b.viewport(width,height);
  await b.navigate(url);
  assert((await state()).reduced,'dedicated reduced-motion preference not honored');
  assert(await b.evaluate('document.documentElement.clientWidth===document.documentElement.scrollWidth'));
}
async function split() {
  await b.click('[data-launcher]');
  await b.click('[data-app=editor]');
  await b.click('[data-snap]');
  await b.click('[data-preset=split]');
  const s=await state();
  assert.equal(s.spaces[0].layout,'split');
  assert.deepEqual(s.spaces[0].apps,['files','editor']);
  const boxes=await geometry();
  assert.equal(boxes.length,2);
  assert(boxes[0][1]+boxes[0][3]<=boxes[1][1],'split windows overlap');
  return boxes;
}
async function switchTo(index) {
  await b.click('[data-overview]');
  assert(await b.evaluate("getComputedStyle(document.querySelector('#popover')).opacity==='1'"));
  await b.click('[data-space="'+index+'"]');
  assert.equal((await state()).current,index);
}
try {
  await layout(1440,900);
  await b.click('[data-snap]');
  assert(await b.evaluate("document.querySelector('[data-preset=split]').disabled"));
  await b.key(esc);
  assert(await active('[data-snap]'));
  const desktop=await split();
  await b.click('[data-window-snap=files]');
  await b.key(esc);
  assert(await active('[data-window-snap=files]'));
  assert.deepEqual(await geometry(),desktop);
  await switchTo(1); await switchTo(0);
  assert.deepEqual(await geometry(),desktop);

  await b.click('[data-quick]');
  const reached=new Set();
  for(let i=0;i<9;i++){
    await b.key(tab);
    assert(await active('#popover *'),'Tab left the modal');
    reached.add(await b.evaluate('document.activeElement.outerHTML.split(">")[0]'));
  }
  assert(reached.size>=7,'Tab did not cycle the controls');
  await b.click('[data-setting=dark]');
  assert((await state()).dark);
  await b.key(esc);
  assert(await active('[data-quick]'));
  await switchTo(1); assert((await state()).dark);

  await layout(390,844);
  const mobile=await split();
  await switchTo(1); await switchTo(0);
  assert.deepEqual(await geometry(),mobile);
  assert((await b.evaluate('document.getAnimations().length'))===0,'reduced mode animated');
  console.log('PASS: pointer/keyboard, exact restore, modal Tab/Escape, theme, mobile and reduced motion.');
} finally {
  await b.close();
}
