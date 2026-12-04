import { readFile } from 'node:fs/promises';
import { join } from 'node:path';
import { launch } from './bidi.mjs';

const captureDir = process.argv[2];
if (!captureDir) throw Error('Usage: FORMA_BROWSER=zen node tests/native-parity.mjs <directory of native frame .txt files>');
const browser = await launch();
const max = { x: 0, y: 0, width: 0, height: 0, radiusX: 0, radiusY: 0 };
const issues = [];
let count = 0;
try {
  await browser.viewport(1440, 900);
  await browser.navigate(new URL('../prototype/index.html', import.meta.url).href);
  for (const action of ['power', 'restart', 'sleep', 'lock'])
    for (const direction of ['forward', 'reverse'])
      for (const t of [0, 33, 67, 100, 167, 250]) {
        const name = [action, direction, t].join('-');
        const text = await readFile(join(captureDir, name + '.txt'), 'utf8');
        const json = text.split('\n').find(line => line.startsWith('{"view":'));
        if (!json) throw Error('Missing Qt frame JSON in ' + name);
        const native = JSON.parse(json);
        const reverse = direction === 'reverse';
        const expected = reverse ? 'power' : 'confirm';
        const web = await browser.evaluate(`(() => {
          const s = window.formaMotion.sample(${t},{action:${JSON.stringify(action)},reverse:${reverse}});
          const {x,y} = document.querySelector('#sheet').getBoundingClientRect();
          return {view:s.view, x:s.shape.left-x, y:s.shape.top-y, width:s.shape.width, height:s.shape.height, radius:s.shape.borderRadius};
        })()`);
        if (native.view !== expected || web.view !== expected || native.t !== t || native.mock ||
            native.carrying !== (t < 250)) issues.push(name + ': incorrect view, frame, carrier or side effect');
        const used = cssRadii(web.radius, web.width, web.height);
        const qt = {x:native.usedRadii.map(pair => pair[0]),y:native.usedRadii.map(pair => pair[1])};
        // At settled reverse, the Qt capture deliberately focuses the selected tile;
        // the toolbar-driven web capture leaves focus on the toolbar. Compare motion
        // geometry here and cover focus appearance in separate input tests.
        const sameFocusState = !(reverse && t===250);
        for (const [k,v] of Object.entries({x:Math.abs(web.x-native.pose.x), y:Math.abs(web.y-native.pose.y),
          width:Math.abs(web.width-native.pose.w), height:Math.abs(web.height-native.pose.h),
          ...(sameFocusState ? {radiusX:largestDiff(used.x,qt.x), radiusY:largestDiff(used.y,qt.y)} : {})})) {
          if (!Number.isFinite(v)) throw Error('Invalid geometry ' + name + ': ' + k);
          max[k] = Math.max(max[k], v);
          if (v > (k.startsWith('radius')?3:4)) issues.push(name + ': ' + k + ' differs by ' + v.toFixed(2) + ' logical px');
        }
        count++;
      }
} finally {
  await browser.close();
}
console.log(JSON.stringify({ frames: count, maximumLogicalPx: max, issues }, null, 2));
if (issues.length) process.exitCode = 1;


function largestDiff(a,b) { return Math.max(...a.map((v,i)=>Math.abs(v-b[i]))); }
function cssRadii(value,w,h) {
  function expand(source) {
    const terms=source.match(/calc\([^)]*\)|-?[\d.]+(?:px|%)/g);
    if (!terms || ![1,2,3,4].includes(terms.length)) throw Error('Unsupported CSS border-radius: '+value);
    const [a,b=a,c=a,d=b]=terms;
    return [a,b,c,d];
  }
  function length(term,side) {
    const n=[...term.matchAll(/([+-]?\s*[\d.]+)(px|%)/g)];
    return n.reduce((sum,[,raw,unit])=>sum+Number(raw.replace(/\s/g,''))*(unit==='%'?side/100:1),0);
  }
  const [horizontal,vertical=horizontal]=value.split('/');
  const x=expand(horizontal).map(t=>length(t,w)), y=expand(vertical).map(t=>length(t,h));
  const scale=Math.min(1,w/(x[0]+x[1]),w/(x[2]+x[3]),h/(y[0]+y[3]),h/(y[1]+y[2]));
  return {x:x.map(n=>n*scale),y:y.map(n=>n*scale)};
}
