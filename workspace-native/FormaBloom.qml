import QtQuick

// The lobes are painted behind the label. Only their orbit and reach change.
// Rotation is on the outer item, so the glyph and hit box have no transform.
Item {
    id: bloom
    required property color fill
    property int lobes: 9
    property real phase: 1
    property real reach: 1
    property real twist: 0
    rotation: (phase - 1) * 112 + twist
    readonly property real r: Math.max(0, Math.min(1.15, phase * reach))
    Rectangle {
        anchors.centerIn: parent
        width: parent.width * (.72 + .10 * bloom.r)
        height: width
        radius: width / 2
        color: bloom.fill
    }
    Repeater {
        model: bloom.lobes
        Rectangle {
            required property int index
            readonly property real angle: 2 * Math.PI * index / bloom.lobes
            readonly property real spoke: bloom.width * (.17 + .16 * bloom.r)
            width: bloom.width * .34
            height: width
            radius: width / 2
            x: (bloom.width - width) / 2 + spoke * Math.cos(angle)
            y: (bloom.height - height) / 2 + spoke * Math.sin(angle)
            color: bloom.fill
            antialiasing: true
        }
    }
}
