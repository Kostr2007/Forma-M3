import QtQuick

Item {
    id: face
    property real impulse: 0
    property string sign
    property string shown
    property color ink
    property color base
    property int labelSize: 13
    property int labelWeight: Font.Normal
    property real pressDepth: 0
    property bool animatedTransport: false
    property bool animatedLayout: false
    property real layoutPosition: shown === "RU" ? 1 : 0
    Behavior on layoutPosition {
        enabled: face.animatedLayout
        NumberAnimation { duration: 145; easing.type: Easing.OutCubic }
    }
    readonly property real labelWidth: Math.min(labelMetrics.advanceWidth, Math.max(0, width - (sign ? 30 : 10)))
    readonly property real groupLeft: (width - (shown ? labelWidth + (sign ? 23 : 0) : 19)) / 2
    TextMetrics { id: labelMetrics; text: face.shown; font.pixelSize: face.labelSize; font.weight: face.labelWeight }
    property real playing: face.sign === "pause" ? 1 : 0
    Behavior on playing {
        enabled: face.animatedTransport
        NumberAnimation { duration: 155; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.2, 0.8, 0.2, 1, 1, 1] }
    }

    Item {
        visible: face.sign !== "" && !face.animatedTransport
        x: Math.round(face.groupLeft)
        anchors.verticalCenter: parent.verticalCenter
        width: 19; height: 19
        rotation: (face.sign === "forma" ? 135 : face.sign === "clock" ? 38 : face.sign === "bell" ? -26 : -11) * face.impulse
        scale: 1 + .14 * face.impulse
        FormaGlyph { visible: face.sign !== "forma"; anchors.fill: parent; sign: face.sign; tint: face.ink }
        Loader {
            active: face.sign === "forma"
            anchors.centerIn: parent
            width: 21; height: width
            sourceComponent: FormaBloom {
                fill: face.ink
                lobes: 8
                Rectangle {
                    anchors.centerIn: parent
                    width: 8; height: width
                    rotation: 45; radius: 2
                    color: face.base
                }
            }
        }
    }
    Item {
        visible: face.animatedTransport
        x: Math.round(face.groupLeft)
        anchors.verticalCenter: parent.verticalCenter
        width: 19; height: 19
        scale: 1 - .14 * face.pressDepth
        Behavior on scale {
            enabled: face.animatedTransport
            NumberAnimation { duration: face.pressDepth > 0 ? 75 : 125; easing.type: Easing.OutCubic }
        }
        Item {
            anchors.fill: parent
            opacity: 1 - face.playing
            scale: 1 - .13 * face.playing
            FormaGlyph { anchors.fill: parent; tint: face.ink; sign: "play" }
        }
        Item {
            anchors.fill: parent
            opacity: face.playing
            scale: .87 + .13 * face.playing
            FormaGlyph { anchors.fill: parent; tint: face.ink; sign: "pause" }
        }
    }
    Item {
        visible: face.animatedLayout
        width: parent.width; height: 20
        anchors.verticalCenter: parent.verticalCenter
        clip: true
        Repeater {
            model: ["EN","RU"]
            Text {
                required property int index
                required property string modelData
                width: parent.width; height: parent.height
                y: (index - face.layoutPosition) * 18
                color: face.ink; text: modelData
                horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                font.pixelSize: face.labelSize; font.weight: face.labelWeight
            }
        }
    }
    Text {
        visible: !!face.shown && !face.animatedLayout
        x: Math.round(face.groupLeft + (face.sign ? 23 : 0))
        anchors.verticalCenter: parent.verticalCenter
        width: face.labelWidth
        horizontalAlignment: Text.AlignLeft
        color: face.ink; text: face.shown
        textFormat: Text.PlainText; elide: Text.ElideRight
        font.pixelSize: face.labelSize
        font.weight: face.labelWeight
    }
}
