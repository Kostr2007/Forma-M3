import QtQuick

// A single directional trace along the inner seam. Never animates the hit area.
Item {
    id: feedback
    required property Submission flow
    required property bool reduced
    required property color ink
    property real travel: 0
    clip: true
    visible: flow.pending && !reduced
    Connections {
        target: feedback.flow
        function onAcknowledged() {
            if (!feedback.reduced) {
                feedback.travel = 0
                sweep.restart()
            }
        }
    }
    onVisibleChanged: if (!visible) sweep.stop()
    // Use elapsed time even when the virtual display has no vblank.
    FrameAnimation {
        id: sweep
        running: false
        onTriggered: {
            const t = Math.min(1, elapsedTime / .44)
            feedback.travel = t * t * (3 - 2 * t)
            if (t === 1) stop()
        }
    }
    Rectangle {
        width: parent.width * .32
        height: 3
        radius: 1.5
        x: (parent.width + width) * feedback.travel - width
        color: feedback.ink
        opacity: sweep.running ? 1 : 0
    }
}
