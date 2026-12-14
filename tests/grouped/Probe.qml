import QtQuick
import QtQuick.Window

Window {
    id: win
    visible: true
    title: "FormaQtProbe"
    width: 800
    height: 200
    Grid {
        columns: 5
        Repeater {
            model: 10
            Rectangle {
                required property int index
                width: 160
                height: 100
                color: index < 5 ? "#faf7f2" : "#242329"
                Text {
                    x: 13; anchors.verticalCenter: parent.verticalCenter
                    text: ["Выбор", "Ссылка", "Текст", "Размер", "Пауза"][index % 5]
                    color: index < 5 ? "#242329" : "#faf7f2"
                    font.pixelSize: 16
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: mouse => win.title = "FormaQtProbe-" + parent.index + "-" + mouse.x + "-" + mouse.y
                    cursorShape: [Qt.ArrowCursor, Qt.PointingHandCursor, Qt.IBeamCursor,
                                  Qt.SizeHorCursor, Qt.WaitCursor][index % 5]
                }
            }
        }
    }
}
