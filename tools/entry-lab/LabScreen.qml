import QtQuick
import QtQuick.Window
import QtQuick.Controls

Window {
    id: scene
    required property string action
    required property string busyText
    required property string doneText
    required property string unavailableText
    required property Component identity
    required property Component baseline
    signal simulate(string outcome, int ticket)
    property alias flow: flow
    readonly property bool night: desktop.dark
    readonly property bool reduced: bridge.reduceMotion || desktop.reduced
    readonly property color ink: night ? "#f0e9f1" : "#211e24"
    readonly property color muted: night ? "#cec4d1" : "#514956"
    readonly property color accent: night ? "#dec1f8" : "#674c7c"
    readonly property color buttonInk: scene.night ? "#332148" : "#ffffff"
    readonly property color secondary: night ? "#514064" : "#efdefe"
    readonly property color card: night ? "#2c2831" : "#fffaff"
    readonly property color error: night ? "#ffb4ab" : "#a52829"
    readonly property int span: Math.min(width - 32, 392)
    property bool reference: false
    property string successMessage: "Проверка пройдена"

    width: 960; height: 720
    visible: true
    color: night ? "#1b181f" : "#f3edf6"
    Submission { id: flow }
    // F1 toggles a static, status-only reference. Never runs the real greeter.
    Loader {
        anchors.centerIn: parent
        active: scene.reference
        sourceComponent: scene.baseline
    }
    Item {
        id: body
        visible: !scene.reference
        width: scene.span
        height: identityBox.height + 156
        anchors.centerIn: parent

        Loader {
            id: identityBox
            width: parent.width
            sourceComponent: scene.identity
        }
        Rectangle {
            width: parent.width
            y: identityBox.height + 8
            height: 148
            radius: 34; topRightRadius: 12
            color: scene.card

            Button {
                id: send
                x: 20; y: 20; width: parent.width - 40; height: 58
                focus: true
                focusPolicy: Qt.StrongFocus
                hoverEnabled: true
                text: flow.pending ? scene.busyText : flow.failed ? "Повторить" :
                      flow.phase === "done" ? scene.doneText : scene.action
                Accessible.name: text
                Accessible.description: message.text
                onClicked: {
                    forceActiveFocus(Qt.TabFocusReason)
                    flow.request()
                }
                Keys.onReturnPressed: event => { if (!event.isAutoRepeat) clicked() }
                Keys.onEnterPressed: event => { if (!event.isAutoRepeat) clicked() }
                background: Rectangle {
                    color: send.down && !flow.pending ? Qt.darker(scene.accent, 1.1) : scene.accent
                    radius: 29; bottomRightRadius: 10
                    Rectangle {
                        anchors.fill: parent; anchors.margins: -5
                        color: "transparent"
                        radius: 34; bottomRightRadius: 15
                        border.color: scene.accent; border.width: send.activeFocus ? 2 : 0
                    }
                    Beam {
                        anchors.bottom: parent.bottom
                        anchors.left: parent.left; anchors.right: parent.right
                        anchors.leftMargin: 29; anchors.rightMargin: 12
                        height: 3; ink: scene.buttonInk
                        flow: scene.flow; reduced: scene.reduced
                    }
                }
                contentItem: Text {
                    text: send.text; color: scene.buttonInk
                    font.pixelSize: 18; font.weight: Font.DemiBold
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
            }

            Item {
                x: 14; y: 86; height: 56; width: parent.width - 28
                Orb {
                    anchors.verticalCenter: parent.verticalCenter
                    x: (parent.width - message.contentWidth) / 2 - width - 8
                    ink: scene.accent; reduced: scene.reduced
                    visible: flow.phase === "waiting"
                }
                Text {
                    id: message
                    anchors.centerIn: parent
                    width: parent.width - (flow.phase === "waiting" ? 68 : 0)
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    font.pixelSize: 15; font.weight: Font.Medium
                    color: flow.failed ? scene.error : scene.muted
                    text: {
                        switch (flow.phase) {
                        case "denied": return "Неверный пароль. Попробуйте ещё раз."
                        case "unavailable": return scene.unavailableText
                        case "sent": return "Запрос отправлен"
                        case "waiting": return "Ждём ответа службы…"
                        case "done": return scene.successMessage
                        default: return "Enter для подтверждения"
                        }
                    }
                    Accessible.role: Accessible.StaticText
                    Accessible.name: text
                }
            }
        }
    }
    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        y: 28; color: scene.muted; font.pixelSize: 13; font.weight: Font.DemiBold
        text: scene.reference ? "СХЕМА ИСХОДНОГО СОСТОЯНИЯ" : "ПРОТОТИП  ·  БЕЗ ВВОДА ДАННЫХ"
    }
    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom; anchors.bottomMargin: 26
        color: scene.muted; font.pixelSize: 13
        text: scene.reference ? "F1   Вернуться в прототип" :
              flow.pending ? "Esc   Отменить проверку" : "Тестовый сеанс"
    }

    Shortcut {
        sequence: "F1"
        enabled: !flow.pending && flow.phase !== "done"
        onActivated: {
            scene.reference = !scene.reference
            if (!scene.reference) send.forceActiveFocus(Qt.TabFocusReason)
        }
    }
    Shortcut { sequence: "F2"; onActivated: scene.simulate("denied", flow.generation) }
    Shortcut { sequence: "F3"; onActivated: scene.simulate("unavailable", flow.generation) }
    Shortcut { sequence: "F4"; onActivated: scene.simulate("done", flow.generation) }
    Shortcut { sequence: "F5"; onActivated: scene.simulate("done", flow.generation - 1) }
    Shortcut {
        sequence: "Escape"
        onActivated: {
            scene.reference = false
            flow.cancel()
            send.forceActiveFocus(Qt.TabFocusReason)
        }
    }
    Connections {
        target: scene.flow
        function onPhaseChanged() {
            if (!flow.pending) send.forceActiveFocus(Qt.TabFocusReason)
            // State and focus only. No event text, identity or credentials.
            console.info("phase", flow.phase, send.activeFocus ? "focused" : "blurred")
        }
    }
    Component.onCompleted: send.forceActiveFocus(Qt.TabFocusReason)
}
