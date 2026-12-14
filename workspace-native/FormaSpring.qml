import QtQuick

// Physical coordinates and velocity survive changes in target and stiffness.
QtObject {
    id: spring
    property real k: 260
    property real damping: 24
    property real value: 0
    property real target: 0
    property real rate: 1
    property real speed: 0
    function snap(v) { target = v; value = v; speed = 0 }
    property real tolerance: .001
    readonly property bool inFlight: !instant && (Math.abs(value-target) > tolerance || Math.abs(speed) > tolerance * 10)
    property bool instant: false
    onInstantChanged: if (instant) snap(target)
    onTargetChanged: if (instant) snap(target)
    property FrameAnimation driver: FrameAnimation {
        running: spring.inFlight
        onTriggered: {
            const dt = Math.min(frameTime, .033) * spring.rate
            let v = spring.speed, x = spring.value
            const steps = Math.max(4, Math.ceil(dt * 120)), h = dt / steps
            for (let i=0; i<steps; ++i) {
                v += (spring.k * (spring.target - x) - spring.damping * v) * h
                x += v * h
            }
            if (Math.abs(spring.target - x) <= spring.tolerance && Math.abs(v) <= spring.tolerance * 10)
                spring.snap(spring.target)
            else {
                spring.speed = v
                spring.value = x
            }
        }
    }
}
