.pragma library

// Forma Rofi's asymmetric rounded-rect warp, adapted from the power menu.
// Move the anchors and transport their Bézier handles with the local
// derivative. This makes the stretched side drain into the resting shape
// without a kink, even for a diagonal tail.
function clamp(t) { return Math.min(1, Math.max(0, t)) }

function springStep(stiffness, damping, ms) {
    const frequency = Math.sqrt(stiffness)
    const damped = frequency * Math.sqrt(1 - damping*damping)
    const t = ms/1000
    return 1-Math.exp(-damping*frequency*t) *
        (Math.cos(damped*t) + damping*frequency/damped*Math.sin(damped*t))
}

function wake(direction, ms, height) {
    const d = direction.split("-")
    const dx = (d.includes("left") ? 1 : 0) - (d.includes("right") ? 1 : 0)
    const dy = (d.includes("up") ? 1 : 0) - (d.includes("down") ? 1 : 0)
    const norm = Math.hypot(dx, dy)
    if (!norm || ms >= 220) return [0, 0]
    const t = Math.max(0, ms)
    // Same lead and lag channels and normalized seam envelope as Forma Rofi.
    // The launcher keeps its existing traveling center; normalize by cell,
    // not by raw pixel travel, so a wide grid doesn't pull a stronger tail.
    const delta = Math.abs(springStep(1067.5,.73,t) - springStep(430,.91,t))
    const normalized = delta/norm
    const u = clamp(normalized/.073)
    const ramp = u*u*u*(u*(u*6-15)+10)
    const end = clamp((220-t)/38)
    const settle = end*end*(3-2*end)
    const stretch = height*.22*1.24*Math.tanh(3.35*delta)*ramp*settle
    return [dx*stretch/norm,dy*stretch/norm]
}

function path(c, w, h, radii, dx, dy) {
    const length = Math.hypot(dx, dy)
    const ux = length > .01 ? dx / length : 0
    const uy = length > .01 ? dy / length : 0
    const corner = radii.reduce((sum,r) => sum+r,0)*.25
    const support = Math.max(1, (w*.5-corner)*Math.abs(ux) + (h*.5-corner)*Math.abs(uy) + corner)
    const k = .5522847498307936
    const [a,b,d,e] = radii
    function point(x,y) { return [x,y] }
    function weight(p) { return clamp(((p[0] - w * .5) * ux + (p[1] - h * .5) * uy) / support) }
    function warp(p) {
        const t = weight(p)
        const shift = length * t * t * (3 - 2 * t)
        return point(p[0] + ux * shift, p[1] + uy * shift)
    }
    function handle(p, h) {
        const t = weight(p)
        const warped = warp(p)
        const vx = h[0] - p[0], vy = h[1] - p[1]
        const project = (length / support) * 6 * t * (1 - t) * (vx * ux + vy * uy)
        return point(warped[0] + vx + ux * project, warped[1] + vy + uy * project)
    }
    function curve(p, p1, p2, q) {
        const h1 = handle(p, p1), h2 = handle(q, p2), end = warp(q)
        c.bezierCurveTo(h1[0], h1[1], h2[0], h2[1], end[0], end[1])
    }
    function edge(p, q) {
        const tx = (q[0] - p[0]) * .5, ty = (q[1] - p[1]) * .5
        for (let i=0; i<2; ++i) {
            const x = p[0] + i*tx, y = p[1] + i*ty
            curve(point(x,y), point(x+tx/3,y+ty/3), point(x+2*tx/3,y+2*ty/3), point(x+tx,y+ty))
        }
    }
    const start = point(a,0)
    const p0 = warp(start)
    c.beginPath()
    c.moveTo(p0[0], p0[1])
    edge(start, point(w-b,0))
    curve(point(w-b,0), point(w-b*(1-k),0), point(w,b*(1-k)), point(w,b))
    edge(point(w,b), point(w,h-d))
    curve(point(w,h-d), point(w,h-d*(1-k)), point(w-d*(1-k),h), point(w-d,h))
    edge(point(w-d,h), point(e,h))
    curve(point(e,h), point(e*(1-k),h), point(0,h-e*(1-k)), point(0,h-e))
    edge(point(0,h-e), point(0,a))
    curve(point(0,a), point(0,a*(1-k)), point(a*(1-k),0), start)
    c.closePath()
}
