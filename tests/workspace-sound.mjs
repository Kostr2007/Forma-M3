import { strict as assert } from 'node:assert';
import { readFileSync, writeFileSync } from 'node:fs';
import { runInNewContext } from 'node:vm';

const source = readFileSync(new URL('../prototype/workspace-sound.js', import.meta.url), 'utf8');
let created=0, at=0, timer=0, peakVoices=0;
const starts=[], buffers=[], ended=new Set(), listeners={};
const doc={visibilityState:'visible',addEventListener(name,fn){listeners[name]=fn;}};
const nav={userActivation:{isActive:false}};
class Context {
  state='suspended';
  currentTime=0;
  destination={};
  constructor(){created++;}
  resume(){this.state='running';return Promise.resolve();}
  createGain(){return {gain:{value:0,cancelScheduledValues(){},setTargetAtTime(v){this.value=v;}},connect(){}};}
  createBuffer(channels,length,rate){
    assert.equal(channels,1);assert.equal(rate,24000);
    return {duration:length/rate, copyToChannel(wave,channel){
      assert.equal(channel,0);
      this.wave=Float32Array.from(wave); buffers.push(this.wave);
    }};
  }
  createBufferSource(){
    return {buffer:null,connect(){},disconnect(){},addEventListener(name,fn){this[name]=fn;},
      start(){ended.add(this);starts.push(this.buffer.wave);peakVoices=Math.max(peakVoices,ended.size);},
      stop(t){timer=t;},
      finish(){ended.delete(this);this.ended();}
    };
  }
}
function tick(ms){at+=ms;for(const node of [...ended])node.finish();}
const win={AudioContext:Context};
runInNewContext(source,{window:win,document:doc,navigator:nav,performance:{now:()=>at},atob});
const a=win.FormaSound;
assert.equal(a.enabled,false);
assert.equal(a.play('panel'),false);
assert.equal(a.setEnabled(true),false);
assert.equal(created,0);
nav.userActivation.isActive=true;
assert.equal(a.setEnabled(true,{isTrusted:false}),false);
assert.equal(created,0);
assert.equal(a.setEnabled(true,{isTrusted:true}),true);
assert.equal(created,1);
assert.equal(a.play('unknown'),false);
assert.equal(a.play('panel'),true);
assert.equal(a.play('snap'),false);
tick(150);
assert.equal(a.play('panel'),false,'same-cue cooldown still active');
assert.equal(a.play('snap'),true);
tick(180);
assert.equal(a.play('space'),true);
doc.visibilityState='hidden'; listeners.visibilitychange();
assert(timer>0,'active cue must stop on backgrounding');
assert.equal(a.play('panel'),false);
tick(250);
doc.visibilityState='visible'; listeners.visibilitychange();
assert.equal(a.play('space'),true);
assert.equal(a.setEnabled(false),false);
assert.equal(a.play('panel'),false);
assert.equal(a.enabled,false);
tick(400);
assert.equal(peakVoices,1);
assert.equal(buffers.length,3,'each cue rendered exactly once');
assert.equal(starts.length,4);

function metrics(samples) {
  let peak=0,square=0,dc=0,jump=0;
  for(let i=0;i<samples.length;i++){
    const x=samples[i];assert(Number.isFinite(x));
    peak=Math.max(peak,Math.abs(x));square+=x*x;dc+=x;
    if(i>0)jump=Math.max(jump,Math.abs(x-samples[i-1]));
  }
  assert(peak>0.065 && peak<.121,'peak out of intended no-clipping range');
  assert.equal(samples[0],0);assert.equal(samples.at(-1),0);
  assert(Math.abs(dc/samples.length)<.001,'DC bias');
  assert(jump<.04,'abrupt adjacent-sample jump');
  return {ms:samples.length/24,peakDbFS:20*Math.log10(peak),rmsDbFS:20*Math.log10(Math.sqrt(square/samples.length))};
}
for(const [i,name] of ['panel','snap','space'].entries()) console.log(name,metrics(buffers[i]));
assert.notDeepEqual(buffers[0],buffers[1]);
assert.notDeepEqual(buffers[1],buffers[2]);

if(process.argv[2]) {
  const RATE=24000, SIZE=RATE*3.5;
  const pcm=new Float32Array(SIZE);
  for(const [at,n] of [[.25,0],[1.2,1],[2.25,2]]) pcm.set(buffers[n],Math.round(at*RATE));
  const wav=Buffer.alloc(44+2*SIZE);
  function magic(s,i){wav.write(s,i,'ascii');}
  magic('RIFF',0);wav.writeUInt32LE(wav.length-8,4);magic('WAVEfmt ',8);
  wav.writeUInt32LE(16,16);wav.writeUInt16LE(1,20);wav.writeUInt16LE(1,22);
  wav.writeUInt32LE(RATE,24);wav.writeUInt32LE(2*RATE,28);
  wav.writeUInt16LE(2,32);wav.writeUInt16LE(16,34);
  magic('data',36);wav.writeUInt32LE(2*SIZE,40);
  pcm.forEach((v,i)=>wav.writeInt16LE(Math.round(v*32768),44+2*i));
  writeFileSync(process.argv[2],wav);
}
console.log('PASS: opt-in / hidden / rate limits / no overlap / bounded PCM');
