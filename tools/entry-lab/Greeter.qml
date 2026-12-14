import QtQuick
import QtQuick.Controls

LabScreen {
    id: login
    title: "FormaGreeterLab"
    property string session: "i3"
    successMessage: "Открыт сеанс " + session
    action: "Войти"
    busyText: "Выполняем вход…"
    doneText: "Сеанс открыт"
    unavailableText: "Служба входа недоступна. Повторите попытку."
    // Same success/failure distinction as the m3 theme; test signals only.
    signal loginFailed(int ticket)
    signal loginSucceeded(int ticket)
    onLoginFailed: ticket => flow.reply(ticket, "denied")
    onLoginSucceeded: ticket => flow.reply(ticket, "done")
    onSimulate: (outcome, ticket) => {
        if (outcome === "denied") loginFailed(ticket)
        else if (outcome === "done") loginSucceeded(ticket)
        else flow.reply(ticket, "unavailable")
    }

    identity: Rectangle {
        height: 282; color: login.card
        radius: 38; bottomRightRadius: 12
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            y: 25; width: 86; height: 86
            radius: 43; bottomRightRadius: 12
            color: login.secondary
            Text {
                anchors.centerIn: parent; text: "А"
                font.pixelSize: 46; font.weight: Font.Bold; color: login.accent
            }
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            y: 125; color: login.ink; font.pixelSize: 32; font.weight: Font.DemiBold
            text: "Алекс"
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            y: 171; color: login.muted; font.pixelSize: 15
            text: "Выберите сеанс"
        }
        Row {
            x: 20; y: 208; width: parent.width - 40; spacing: 4
            ButtonGroup { id: sessions }
            Repeater {
                model: ["i3", "i3 · Тест"]
                Button {
                    id: option
                    required property string modelData
                    required property int index
                    text: modelData
                    width: (parent.width - 4) / 2; height: 48
                    ButtonGroup.group: sessions
                    checked: index === 0
                    onCheckedChanged: if (checked) login.session = modelData
                    checkable: true
                    enabled: !login.flow.pending && login.flow.phase !== "done"
                    Keys.onReturnPressed: checked = true
                    background: Rectangle {
                        radius: 24
                        topLeftRadius: option.index ? 8 : 24
                        bottomLeftRadius: topLeftRadius
                        topRightRadius: option.index ? 24 : 8
                        bottomRightRadius: topRightRadius
                        color: option.checked ? login.secondary : login.color
                        border.color: login.accent; border.width: option.activeFocus ? 2 : 0
                    }
                    contentItem: Text {
                        text: (option.checked ? "✓  " : "") + option.text
                        color: login.ink; font.pixelSize: 16; font.weight: Font.Medium
                        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                    }
                }
            }
        }
    }
    baseline: Rectangle {
        width: login.span; height: 205; color: login.card; radius: 28
        Text { anchors.horizontalCenter: parent.horizontalCenter; y: 25; color: login.ink; text: "Алекс"; font.pixelSize: 28 }
        Rectangle {
            x: 22; y: 84; width: parent.width - 44; height: 52; radius: 26; color: login.secondary
            Text { anchors.centerIn: parent; text: "Вход  →"; color: login.ink; font.pixelSize: 17 }
        }
        Text { anchors.horizontalCenter: parent.horizontalCenter; y: 155; color: login.error; text: "Неверный пароль"; font.pixelSize: 16 }
    }
}
