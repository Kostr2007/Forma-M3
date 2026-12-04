import { strict as assert } from 'node:assert';
import { readFileSync } from 'node:fs';
import { runInNewContext } from 'node:vm';

const source = readFileSync(new URL('../launcher/DropContour.js', import.meta.url), 'utf8');
const {wake, path} = runInNewContext(source.replace(/^\.pragma library\s*/, '') + '\n({wake,path})');
const directions = ['left','right','up','down','up-left','up-right','down-left','down-right'];
const radii = [21.5,21.5,21.5,21.5];
const length = ([x,y]) => Math.hypot(x,y);
const sub = (a,b) => [a[0]-b[0],a[1]-b[1]];
const dot = (a,b) => a[0]*b[0]+a[1]*b[1];

function outline(w,h,tail) {
    const curves=[];
    let first, at, moves=0, closes=0;
    path({
        beginPath() {},
        moveTo(x,y) { moves++; first=at=[x,y]; },
        bezierCurveTo(x,y,a,b,c,d) { const end=[c,d]; curves.push([at,[x,y],[a,b],end]); at=end; },
        closePath() { closes++; }
    },w,h,radii,...tail);
    assert.equal(moves,1); assert.equal(closes,1);
    assert(length(sub(first,at))<1e-8);
    assert.equal(curves.length,12);
    for(let i=0;i<curves.length;i++){
        const a=curves[i], b=curves[(i+1)%curves.length];
        const va=sub(a[3],a[2]), vb=sub(b[1],b[0]);
        assert(dot(va,vb)/(length(va)*length(vb))>.999999,'kink between contour segments');
    }
    const p=[];
    for(const c of curves) for(let j=0;j<=32;j++){
        const t=j/32, u=1-t;
        p.push([0,1].map(a=>u*u*u*c[0][a]+3*u*u*t*c[1][a]+3*u*t*t*c[2][a]+t*t*t*c[3][a]));
    }
    return p;
}

let checked=0;
for(const w of [150,303]) for(const dir of directions) {
    const h=64, resting=outline(w,h,[0,0]), peak=wake(dir,79,67), axis=peak.map(v=>v/length(peak));
    const a=resting.map(p=>dot(p,axis));
    for(const t of [0,11,22,44,66,79,100,150,200,220]){
        const v=wake(dir,t,67), b=outline(w,h,v).map(p=>dot(p,axis));
        assert(length(v)<18.3,'over reference power-menu maximum');
        assert(Math.abs(Math.min(...b)-Math.min(...a))<.08,'leading edge moved during tail warp');
        assert(Math.max(...b)<=Math.max(...a)+length(v)+.5,'exceeds subpixel Bézier tolerance');
        if(t===79) assert(Math.max(...b)>Math.max(...a)+12,'no actual stretched rear contour');
        if(t===0 || t===220) assert.equal(length(v),0,'unwanted resting tail');
        checked++;
    }
}
const peaks=directions.map(d=>length(wake(d,79,67)));
assert(Math.max(...peaks)-Math.min(...peaks)<1e-8,'axis or diagonal gets a stronger tail');
console.log(`${checked} shape samples; single closed contour, tangent joins, zero rest tail; peak ${peaks[0].toFixed(2)} px in every direction.`);
