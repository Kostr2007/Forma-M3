import QtQuick

Item {
    id: orb
    required property color ink
    required property bool reduced
    width: 24; height: 24
    property real angle: 0
    FrameAnimation {
        running: orb.visible && !orb.reduced
        onTriggered: orb.angle = (elapsedTime % 2.15) * Math.PI * 2 / 2.15
    }
    // Two rings of points. Depth changes the dot size. The label stays still.
    Repeater {
        model: 16
        Rectangle {
            required property int index
            readonly property real az: Math.PI * (index % 8) / 4 + (orb.reduced ? 0 : orb.angle) + (index >= 8 ? .35 : 0)
            readonly property real depth: Math.sin(az)
            width: 2.6 + depth * .8; height: width
            x: 12 + Math.cos(az) * 8 - width / 2
            y: 12 + (index < 8 ? -4 : 4) + 3.8 * depth - height / 2
            radius: width / 2
            color: orb.ink
            opacity: .73 + .26 * depth
        }
    }
}
