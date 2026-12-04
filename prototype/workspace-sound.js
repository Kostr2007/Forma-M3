/* Forma sound studies: original, procedural UI cues; no network or asset load. */
(() => {
  "use strict";
  const RATE = 48000;
  const TAU = 2 * Math.PI;
  const GAP = 85, SAME_CUE = 170;
  const CUES = Object.freeze({
    // A soft edge opens into a small cavity.
    panel: { duration:.147, peak:.073, seed:617, voices:[
      [0, 466, 580, .044, .017, .61, .095],
      [.012, 933, 1030, .051, .012, .16, .14],
      [.035, 698, 702, .043, .013, .21, .1]
    ], air:[.044, .019, .19] },
    // Two short points settle into one surface; no sustained interval.
    snap: { duration:.139, peak:.092, seed:911, voices:[
      [0, 810, 596, .024, .006, .45, .13],
      [.017, 658, 547, .048, .009, .7, .07],
      [.019, 1458, 1188, .026, .007, .14, .2]
    ], air:[.039, .015, .18] },
    // Subtle lower body + rising, receding breath for a new workspace.
    space: { duration:.234, peak:.084, seed:1201, voices:[
      [0, 331, 475, .087, .040, .64, .1],
      [.036, 517, 698, .065, .027, .31, .12],
      [.045, 986, 1130, .051, .024, .12, .085]
    ], air:[.092, .039, .23] }
  });
  const cosine = t => .5 - .5 * Math.cos(Math.PI * Math.max(0, Math.min(1, t)));

  function render(spec) {
    const wave = new Float32Array(Math.ceil(RATE * spec.duration));
    let state = spec.seed >>> 0, low = 0, high = 0, peak = 0;
    for (let i=0; i<wave.length; ++i) {
      const t = i/RATE;
      let sample=0;
      for (const [delay, start, end, decay, attack, level, sweep] of spec.voices) {
        const d=t-delay;
        if (d<0) continue;
        const phase = TAU*(end*d + (start-end)*sweep*(1-Math.exp(-d/sweep)));
        sample += level * cosine(d/attack) * Math.exp(-d/decay) * Math.sin(phase);
      }
      state ^= state<<13; state ^= state>>>17; state ^= state<<5;
      const noise=(state>>>0)/2147483648-1;
      low += .027*(noise-low);
      high += .18*(noise-high);
      const [decay, attack, level] = spec.air;
      sample += (high-low) * level * Math.exp(-t/decay) * cosine(t/attack);
      sample *= cosine((spec.duration-t)/.043);
      wave[i]=sample;
      peak=Math.max(peak,Math.abs(sample));
    }
    const gain=spec.peak/peak;
    for (let i=0; i<wave.length; ++i) wave[i]*=gain;
    wave[0]=wave[wave.length-1]=0;
    return wave;
  }

  let ctx, output, live, enabled=false, revision=0, last=-Infinity;
  const played=new Map(), samples=new Map();
  const supported = () => typeof (window.AudioContext || window.webkitAudioContext) === "function";
  function stopVoice() {
    if (!live) return;
    try { live.stop(ctx.currentTime+.012); } catch {}
  }
  function volume(on) {
    const at=ctx.currentTime;
    output.gain.cancelScheduledValues(at);
    output.gain.setTargetAtTime(on ? 1 : 0, at, .004);
  }
  function setEnabled(on, event) {
    if(!on) {
      enabled=false; revision++;
      if(output) { volume(false); stopVoice(); }
      return false;
    }
    if(!supported() || document.visibilityState === "hidden") return false;
    // The browser's transient permission is authoritative. Also reject an
    // explicitly passed synthetic or already-detached event.
    if (event && !event.isTrusted) return false;
    if (navigator.userActivation ? !navigator.userActivation.isActive : !event?.isTrusted) return false;
    try {
      if(!ctx || ctx.state==="closed") {
        ctx=new (window.AudioContext || window.webkitAudioContext)();
        output=ctx.createGain(); output.gain.value=0; output.connect(ctx.destination);
        samples.clear();
      }
      enabled=true;
      const attempt=++revision;
      volume(true);
      if(ctx.state!=="running") {
        const pending=ctx.resume();
        if(pending && typeof pending.catch==="function") {
          const requested=ctx;
          pending.catch(() => { if(ctx===requested && revision===attempt) enabled=false; });
        }
      }
      return true;
    } catch { enabled=false; return false; }
  }
  function play(name) {
    if(!Object.hasOwn(CUES,name) || !enabled || !ctx || ctx.state!=="running"
       || document.visibilityState === "hidden") return false;
    const at=performance.now();
    // Never queue a delayed sound: focus repeat, duplicate action or a
    // currently audible cue is discarded, not played out of context later.
    if(live || at-last<GAP || at-(played.get(name)??-Infinity)<SAME_CUE) return false;
    try {
      let buffer=samples.get(name);
      if(!buffer) {
        const data=render(CUES[name]);
        buffer=ctx.createBuffer(1,data.length,RATE);
        buffer.copyToChannel(data,0);
        samples.set(name,buffer);
      }
      const node=ctx.createBufferSource();
      node.buffer=buffer;
      node.connect(output);
      node.addEventListener("ended",() => { if(live===node) live=null; node.disconnect(); });
      node.start();
      live=node;
      last=at; played.set(name,at);
      return true;
    } catch { return false; }
  }
  document.addEventListener("visibilitychange",() => {
    if(document.visibilityState === "hidden" && output) { volume(false); stopVoice(); }
    else if(enabled && output && ctx.state==="running") volume(true);
  });
  window.FormaSound=Object.freeze({
    get supported() { return supported(); },
    get enabled() { return enabled; },
    setEnabled, play
  });
})();
