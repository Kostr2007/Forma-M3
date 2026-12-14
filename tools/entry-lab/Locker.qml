import QtQuick

LabScreen {
    id: lock
    title: "FormaLockerLab"
    action: "Разблокировать"
    busyText: "Проверяем…"
    doneText: "Доступ восстановлен"
    unavailableText: "Проверка недоступна. Сеанс остаётся заблокирован."
    // i3lock-color uses an indicator and status text, not a session selector.
    // Simulate verifying/wrong only. A lock acquisition failure is not an auth failure.
    signal wrong(int ticket)
    onWrong: ticket => flow.reply(ticket, "denied")
    onSimulate: (outcome, ticket) => {
        if (outcome === "denied") wrong(ticket)
        else flow.reply(ticket, outcome)
    }

    identity: Item {
        height: 290
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            font.pixelSize: 18; font.weight: Font.Medium; color: lock.muted
            text: "Суббота, 12 декабря"
        }
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            y: 16
            Repeater {
                model: ["12", ":", "48"]
                Text {
                    required property string modelData
                    text: modelData; font.pixelSize: Math.min(116, lock.span * .31)
                    font.weight: Font.Bold; color: text === ":" ? lock.accent : lock.ink
                }
            }
        }
        Rectangle {
            width: 68; height: 68; y: 156; anchors.horizontalCenter: parent.horizontalCenter
            radius: 34; bottomRightRadius: 11; color: lock.secondary
            Rectangle {
                x: 24; y: 16; width: 20; height: 24; radius: 10; color: "transparent"
                border.color: lock.accent; border.width: 4
                visible: lock.flow.phase !== "done"
            }
            Rectangle {
                x: 19; y: 29; width: 30; height: 23; radius: 6; color: lock.accent
                visible: lock.flow.phase !== "done"
                Rectangle { anchors.centerIn: parent; width: 4; height: 9; radius: 2; color: lock.buttonInk }
            }
            Text { anchors.centerIn: parent; text: "✓"; font.pixelSize: 32; color: lock.accent; visible: lock.flow.phase === "done" }
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            y: 237; color: lock.ink; font.pixelSize: 22; font.weight: Font.DemiBold
            text: lock.flow.phase === "done" ? "Можно продолжить" : "Сеанс заблокирован"
        }
    }
    baseline: Rectangle {
        width: 298; height: width; radius: width / 2
        color: lock.card; border.color: lock.error; border.width: 5
        Text { anchors.horizontalCenter: parent.horizontalCenter; y: 65; color: lock.ink; text: "12:48"; font.pixelSize: 68; font.weight: Font.Bold }
        Text { anchors.horizontalCenter: parent.horizontalCenter; y: 158; color: lock.muted; text: "Сб, 12 декабря"; font.pixelSize: 17 }
        Text { anchors.horizontalCenter: parent.horizontalCenter; y: 211; color: lock.error; text: "Неверный пароль"; font.pixelSize: 17 }
    }
}
