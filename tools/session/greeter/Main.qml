// Use the system Material You palette with packaged Forma defaults.
import QtQuick
import QtQuick.Controls

Rectangle {
    id: root
    width: 2560
    height: 1440
    color: "#101520" // фон последнего кадра Plymouth

    // ── палитра ──
    function c(name) {
        var v = config.stringValue(name)
        return v && v.length > 0 ? v : "#ff00ff"
    }
    // цвет палитры с прозрачностью
    function a(name, alpha) {
        var k = Qt.darker(c(name), 1.0)
        return Qt.rgba(k.r, k.g, k.b, alpha)
    }
    // шрифты — те же, что во всей системе (m3 пишет их в theme.conf.user)
    readonly property string fontText: config.stringValue("font") || "Google Sans"
    readonly property string fontDisplay: config.stringValue("fontDisplay") || "Google Sans Flex"
    readonly property string fontIcons: "Material Symbols Rounded"
    // M3 Motion
    readonly property var decel: [0.05, 0.7, 0.1, 1.0, 1, 1]
    readonly property var standard: [0.2, 0.0, 0.0, 1.0, 1, 1]
    readonly property real s: Math.max(.58, Math.min(1.6, height / 1030, width / 560)) // масштаб под экран

    property int sessionIndex: sessionModel.lastIndex >= 0 ? sessionModel.lastIndex : 0
    property int userIndex: userModel.lastIndex >= 0 ? userModel.lastIndex : 0
    property string userName: userModel.lastUser
    property string realName: ""
    property bool busy: false
    property bool authenticated: false
    property real foregroundOpacity: authenticated ? 0.0 : 1.0
    Behavior on foregroundOpacity { enabled: !root.reduced;
        NumberAnimation { duration: 220; easing.type: Easing.BezierSpline; easing.bezierCurve: root.standard }
    }

    readonly property bool reduced: config.stringValue("reducedMotion") === "true" || config.stringValue("animations") === "false"
    property bool prolonged: false
    Timer {
        interval: 2000
        running: root.busy && !root.authenticated
        onTriggered: if (root.busy && !root.authenticated) root.prolonged = true
    }
    Shortcut {
        sequence: "F6"
        enabled: !root.busy
        onActivated: sessionMenu.open()
    }
    // Xsetup draws the same public, already centre-cropped frame with feh --bg-fill.
    // Keep it mounted throughout authentication. Only the UI fades.
    Rectangle { anchors.fill: parent; color: root.c("surface") }
    Image {
        id: wallpaper
        anchors.fill: parent
        source: "file:///var/lib/m3-sddm/wallpaper.jpg"
        fillMode: Image.PreserveAspectCrop
        horizontalAlignment: Image.AlignHCenter
        verticalAlignment: Image.AlignVCenter
        asynchronous: false
        cache: false
    }
    Rectangle {
        anchors.fill: parent
        visible: wallpaper.status === Image.Ready
        color: root.c("surface")
        opacity: root.foregroundOpacity * 0.21
    }

    // Two related silhouettes. The clock unfurls from the centre of its dial.
    readonly property bool wide: width >= 980 * s && width > height * 1.14
    readonly property real dialSize: Math.min(width * (wide ? .43 : .80), height * (wide ? .61 : .39))
    readonly property real gap: Math.max(12, 24 * s)
    readonly property real centre: height * (wide ? .48 : .45)
    readonly property real startX: (width - dialSize - gap - card.width) / 2
    property real appear: 0
    Behavior on appear {
        enabled: !root.reduced
        NumberAnimation { duration: 865; easing.type: Easing.BezierSpline; easing.bezierCurve: [.18, .86, .22, 1, 1, 1] }
    }

    component Corolla: Item {
        id: corolla
        required property color paint
        property int count: 12
        property real open: 1
        property real turn: 0
        property real depth: .365
        rotation: (open - 1) * 114 + turn
        Rectangle {
            anchors.centerIn: parent
            width: parent.width * .82; height: width; radius: width/2
            color: corolla.paint
        }
        Repeater {
            model: corolla.count
            Rectangle {
                required property int index
                readonly property real angle: Math.PI * 2 * index / corolla.count
                readonly property real path: corolla.width * (.205 + (corolla.depth-.205) *
                    Math.min(1.05, Math.max(0, corolla.open * 1.45 - index / corolla.count * .45)))
                width: corolla.width * (1 - 2*corolla.depth)
                height: width; radius: width/2
                x: (corolla.width-width)/2 + path * Math.cos(angle)
                y: (corolla.height-height)/2 + path * Math.sin(angle)
                color: corolla.paint; antialiasing: true
            }
        }
    }

    Item {
        id: dial
        width: root.dialSize; height: width
        x: root.wide ? root.startX : (root.width-width)/2
        y: root.wide ? root.centre - width/2 : card.baseY - root.gap - width
        opacity: root.foregroundOpacity
        property date now: new Date()
        property real minute: now.getMinutes()
        property real hand: minute
        Behavior on hand { enabled: !root.reduced; NumberAnimation { duration: 680; easing.type: Easing.OutBack } }
        Timer {
            interval: 1000; repeat: true; running: !root.authenticated
            onTriggered: {
                const d = new Date()
                if (d.getMinutes() !== dial.now.getMinutes()) {
                    dial.minute += (60 + d.getMinutes() - dial.now.getMinutes()) % 60
                    dial.now = d
                }
            }
        }
        scale: .54 + .46 * root.appear
        Corolla {
            anchors.fill: parent; paint: root.c("primary_container")
            open: root.appear; turn: root.busy ? 24 : 0
            Behavior on turn { enabled: !root.reduced; NumberAnimation { duration: 510; easing.type: Easing.OutBack } }
        }
        Repeater {
            model: 12
            Item {
                required property int index
                anchors.fill: parent
                rotation: index * 30 + (root.appear - 1) * 60
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: parent.height * .074
                    width: parent.width * (index % 3 ? .012 : .017)
                    height: width * (index % 3 ? 1 : 2.35)
                    color: root.c("on_primary_container"); radius: width/2
                    opacity: root.appear * (index % 3 ? .65 : .94)
                }
            }
        }
        Item {
            anchors.fill: parent
            rotation: dial.hand * 6 + (root.appear - 1) * 165
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter; y: parent.height * .057
                width: parent.width * .059; height: width; radius: width/2
                color: root.c("primary")
                border.width: Math.max(1,width * .1); border.color: root.c("primary_container")
            }
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            y: parent.height * (.20 + .08 * (1-root.appear)); height: parent.height * .11
            width: parent.width * .7
            text: Qt.locale("ru_RU").toString(dial.now, "dddd").toUpperCase()
            font.family: root.fontText; font.pixelSize: dial.width * .043; font.weight: Font.DemiBold
            font.letterSpacing: dial.width * .004
            color: root.c("on_primary_container"); horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
        }
        Text {
            anchors.centerIn: parent; anchors.verticalCenterOffset: -dial.width * .012
            text: Qt.formatTime(dial.now, "HH:mm")
            font.family: root.fontDisplay; font.weight: Font.Bold; font.pixelSize: dial.width * .295
            font.letterSpacing: -dial.width * .014
            color: root.c("on_primary_container")
            width: dial.width * .795; height: dial.height * .36
            horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
            fontSizeMode: Text.HorizontalFit; minimumPixelSize: 24
        }
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            y: parent.height * .67
            height: parent.height * .096; width: date.implicitWidth + dial.width * .085
            color: root.c("primary"); radius: height/2
            Text {
                id: date; anchors.centerIn: parent
                text: Qt.locale("ru_RU").toString(dial.now, "d MMMM")
                font.family: root.fontText; font.pixelSize: dial.width * .05; font.weight: Font.DemiBold
                color: root.c("on_primary")
            }
        }
    }
    // ── карточка входа ──
    Rectangle {
        id: card
        width: Math.min(root.width - 32, 535 * root.s)
        height: cardCol.implicitHeight + 64 * root.s
        x: root.wide ? root.startX + root.dialSize + root.gap + (1-reveal) * (-130*root.s) : (root.width-width)/2
        readonly property real baseY: root.wide ? root.centre-height/2
            : root.centre + (root.dialSize + root.gap-height)/2
        y: baseY + (root.wide ? 0 : (1-reveal)*32*root.s)
        property real reveal: 0
        opacity: Math.min(1,reveal * 2) * root.foregroundOpacity
        enabled: !root.busy
        radius: Math.min(height/2, 72 * root.s)
        bottomLeftRadius: root.wide ? 18 * root.s : radius
        topRightRadius: root.wide ? radius : 18 * root.s
        color: root.c("surface_container")
        Component.onCompleted: reveal = 1
        Behavior on reveal { enabled: !root.reduced; NumberAnimation { duration: 650; easing.type: Easing.OutQuint } }

        Column {
            id: cardCol
            anchors.centerIn: parent
            width: parent.width - 64 * root.s
            spacing: 20 * root.s

            // аватар: первая буква имени в круге primary-container
            Rectangle {
                id: avatar
                anchors.horizontalCenter: parent.horizontalCenter
                width: 98 * root.s; height: width; radius: width / 2
                color: root.c("primary_container")
                Corolla {
                    anchors.centerIn: parent
                    width: parent.width * 1.23; height: width
                    paint: root.c(error.visible ? "error" : "tertiary_container")
                    count: 9; depth: .33; open: root.appear
                    turn: error.visible ? -48 : root.busy ? 105 : password.text.length ? 35 : 0
                    Behavior on turn { enabled: !root.reduced; NumberAnimation { duration: 510; easing.type: Easing.OutBack } }
                }
                Text {
                    anchors.centerIn: parent
                    visible: error.visible || (root.busy && !root.prolonged)
                    text: error.visible ? "refresh" : "more_horiz"
                    font.family: root.fontIcons; font.pixelSize: 46 * root.s
                    color: error.visible ? root.c("surface") : root.c("on_tertiary_container")
                }
                Orb { anchors.centerIn: parent; visible: root.busy && root.prolonged; ink: root.c("on_tertiary_container"); reduced: root.reduced }
                Text {
                    anchors.centerIn: parent
                    visible: !root.busy && !error.visible
                    text: (root.realName || root.userName || "?").charAt(0).toUpperCase()
                    font.family: root.fontText
                    font.pixelSize: 52 * root.s
                    font.weight: Font.Bold
                    color: root.c("on_tertiary_container")
                }
            }

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                width: parent.width; elide: Text.ElideRight; horizontalAlignment: Text.AlignHCenter
                text: root.realName || root.userName
                font.family: root.fontText
                font.pixelSize: 30 * root.s
                font.weight: Font.DemiBold
                color: root.c("on_surface")
            }

            // переключение пользователя, если их несколько
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 8 * root.s
                visible: userModel.count > 1
                Repeater {
                    model: userModel
                    delegate: Rectangle {
                        required property int index
                        required property string name
                        required property string realName
                        height: 36 * root.s
                        width: chipText.implicitWidth + 28 * root.s
                        radius: height / 2
                        color: index === root.userIndex ? root.c("secondary_container") : "transparent"
                        border.width: index === root.userIndex ? 0 : 1
                        border.color: root.c("outline")
                        Text {
                            id: chipText
                            anchors.centerIn: parent
                            text: realName || name
                            font.family: root.fontText; font.pixelSize: 15 * root.s; font.weight: Font.Medium
                            color: index === root.userIndex ? root.c("on_secondary_container") : root.c("on_surface_variant")
                        }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: { root.userIndex = index; root.userName = name; root.realName = realName; password.forceActiveFocus() }
                        }
                    }
                }
            }

            // поле пароля + кнопка входа
            Row {
                width: parent.width
                spacing: 12 * root.s

                Rectangle {
                    id: field
                    width: parent.width - go.width - parent.spacing
                    height: 68 * root.s
                    radius: height / 2; topRightRadius: height * .21; bottomRightRadius: topRightRadius
                    color: root.c("surface_container_highest")
                    border.width: password.activeFocus ? 2 : 0
                    border.color: error.visible ? root.c("error") : root.c("primary")
                    Behavior on border.color { enabled: !root.reduced; ColorAnimation { duration: 200 } }

                    Text {
                        id: lockIcon
                        anchors.left: parent.left; anchors.leftMargin: 20 * root.s
                        anchors.verticalCenter: parent.verticalCenter
                        text: "lock"
                        font.family: root.fontIcons; font.pixelSize: 24 * root.s
                        color: password.activeFocus ? root.c("primary") : root.c("on_surface_variant")
                    }
                    Item {
                        anchors.left: parent.left; anchors.right: parent.right
                        anchors.leftMargin: parent.height / 2; anchors.rightMargin: parent.height / 2
                        anchors.bottom: parent.bottom; height: 4; clip: true
                        visible: root.busy && !root.authenticated && !root.reduced
                        Rectangle {
                            width: parent.width * .32; height: 4; radius: 2
                            color: root.c("primary")
                            x: (parent.width + width) * Math.min(1, beam.elapsedTime / .44) - width
                            visible: beam.running
                            FrameAnimation {
                                id: beam; running: false
                                onTriggered: if (elapsedTime >= .44) stop()
                            }
                        }
                    }
                    TextField {
                        id: password
                        anchors.left: lockIcon.right; anchors.leftMargin: 12 * root.s
                        anchors.right: parent.right; anchors.rightMargin: 20 * root.s
                        anchors.verticalCenter: parent.verticalCenter
                        echoMode: TextInput.Password
                        passwordCharacter: "●"
                        placeholderText: "Пароль"
                        placeholderTextColor: root.c("on_surface_variant")
                        color: root.c("on_surface")
                        selectionColor: root.c("primary")
                        selectedTextColor: root.c("on_primary")
                        font.family: root.fontText; font.pixelSize: 20 * root.s
                        background: Item {}
                        focus: true
                        onAccepted: root.doLogin()
                        onTextEdited: error.visible = false
                    }
                }

                // FAB «войти»
                Rectangle {
                    id: go
                    width: 68 * root.s; height: width
                    radius: goMouse.pressed ? 12 * root.s : goMouse.containsMouse ? width * .32 : width / 2
                    color: goMouse.containsMouse ? Qt.lighter(root.c("primary"), 1.08) : root.c("primary")
                    Behavior on radius { enabled: !root.reduced; NumberAnimation { duration: 200; easing.type: Easing.BezierSpline; easing.bezierCurve: root.standard } }
                    Text {
                        id: goIcon
                        anchors.centerIn: parent
                        text: root.busy ? "more_horiz" : error.visible ? "refresh" : "arrow_forward"
                        font.family: root.fontIcons; font.pixelSize: 28 * root.s
                        color: root.c("on_primary")

                    }
                    MouseArea { id: goMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.doLogin() }
                }
            }

            // ошибки и Caps Lock
            Item {
                width: parent.width
                height: 32 * root.s
                Text {
                    id: error
                    anchors.centerIn: parent
                    visible: false
                    text: "Не удалось войти. Повторите попытку."
                    font.family: root.fontText; font.pixelSize: 16 * root.s; font.weight: Font.Medium
                    color: root.c("error")
                }
                Row {
                    anchors.centerIn: parent; spacing: 8
                    visible: root.busy && !root.authenticated
                    Text {
                        anchors.verticalCenter: parent.verticalCenter; color: root.c("on_surface")
                        font.family: root.fontText; font.pixelSize: 17 * root.s
                        text: root.prolonged ? "Ждём ответа службы…" : "Выполняем вход…"
                    }
                }
                Rectangle {
                    anchors.centerIn: parent
                    visible: !root.busy && !error.visible && keyboard.capsLock
                    height: 32 * root.s; width: capsRow.implicitWidth + 24 * root.s; radius: height / 2
                    color: root.c("tertiary_container")
                    Row {
                        id: capsRow
                        anchors.centerIn: parent; spacing: 6 * root.s
                        Text { text: "keyboard_capslock"; font.family: root.fontIcons; font.pixelSize: 18 * root.s; color: root.c("on_tertiary_container"); anchors.verticalCenter: parent.verticalCenter }
                        Text { text: "Caps Lock включён"; font.family: root.fontText; font.pixelSize: 14 * root.s; font.weight: Font.Medium; color: root.c("on_tertiary_container"); anchors.verticalCenter: parent.verticalCenter }
                    }
                }
            }
        }
    }

    function doLogin() {
        if (root.busy || root.authenticated) return
        root.busy = true
        error.visible = false
        sddm.login(root.userName, password.text, root.sessionIndex)
        if (root.busy && !root.authenticated && !root.reduced) beam.restart()
    }

    Connections {
        target: sddm
        function onLoginFailed() {
            root.authenticated = false
            root.busy = false
            password.clear()
            error.visible = true
            root.prolonged = false
            beam.stop()
            password.forceActiveFocus()
        }
        function onLoginSucceeded() {
            root.busy = true
            password.clear()
            sessionMenu.close()
            root.authenticated = true
            beam.stop()
            root.prolonged = false
        }
    }

    // ── нижняя панель: сессия, раскладка, питание ──
    component Chip: Rectangle {
        id: chip
        property string icon: ""
        property string label: ""
        signal clicked()
        height: 48 * root.s
        width: chipRow.implicitWidth + 36 * root.s
        radius: height / 2
        color: chipMouse.containsMouse ? root.c("secondary_container") : root.a("surface_container_high", 0.85)
        Behavior on color { enabled: !root.reduced; ColorAnimation { duration: 200 } }
        Row {
            id: chipRow
            anchors.centerIn: parent
            spacing: 10 * root.s
            Text { text: chip.icon; font.family: root.fontIcons; font.pixelSize: 22 * root.s; color: root.c("primary"); anchors.verticalCenter: parent.verticalCenter }
            Text { text: chip.label; font.family: root.fontText; font.pixelSize: 17 * root.s; font.weight: Font.Medium; color: root.c("on_surface"); anchors.verticalCenter: parent.verticalCenter }
        }
        MouseArea { id: chipMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: chip.clicked() }
    }

    component IconButton: Rectangle {
        id: ib
        property string icon: ""
        property string tip: ""
        signal clicked()
        width: 56 * root.s; height: width
        radius: ibMouse.pressed ? 16 * root.s : width / 2
        color: ibMouse.containsMouse ? root.c("primary_container") : root.a("surface_container_high", 0.85)
        Behavior on color { enabled: !root.reduced; ColorAnimation { duration: 200 } }
        Behavior on radius { enabled: !root.reduced; NumberAnimation { duration: 200; easing.type: Easing.BezierSpline; easing.bezierCurve: root.standard } }
        Text {
            anchors.centerIn: parent
            text: ib.icon
            font.family: root.fontIcons; font.pixelSize: 26 * root.s
            color: ibMouse.containsMouse ? root.c("on_primary_container") : root.c("on_surface")
        }
        ToolTip.visible: ibMouse.containsMouse && tip !== ""
        ToolTip.text: tip
        ToolTip.delay: 500
        MouseArea { id: ibMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: ib.clicked() }
    }

    Item {
        id: bottom
        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
        anchors.margins: 40 * root.s
        height: 56 * root.s
        property real reveal: 0
        opacity: reveal * root.foregroundOpacity
        enabled: !root.busy
        Component.onCompleted: reveal = 1
        Behavior on reveal { enabled: !root.reduced; SequentialAnimation { PauseAnimation { duration: 250 } NumberAnimation { duration: 600 } } }

        Row {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            spacing: 12 * root.s

            Chip {
                id: sessionChip
                icon: "desktop_windows"
                label: sessionName.text
                onClicked: sessionMenu.open()
                Text { id: sessionName; visible: false; text: "" }
                Menu {
                    id: sessionMenu
                    transformOrigin: Item.BottomLeft
                    enter: Transition {
                        enabled: !root.reduced
                        NumberAnimation { property: "scale"; from: .78; to: 1; duration: 310; easing.type: Easing.OutBack }
                    }
                    exit: Transition {
                        enabled: !root.reduced
                        NumberAnimation { property: "scale"; to: .78; duration: 150; easing.type: Easing.InCubic }
                    }
                    onClosed: if (!root.busy) password.forceActiveFocus()
                    y: -height - 8 * root.s
                    background: Rectangle { implicitWidth: 260 * root.s; radius: 16 * root.s; color: root.c("surface_container_high") }
                    Repeater {
                        model: sessionModel
                        delegate: MenuItem {
                            required property int index
                            required property string name
                            text: name
                            font.family: root.fontText; font.pixelSize: 16 * root.s
                            contentItem: Text { text: name; font: parent.font; color: index === root.sessionIndex ? root.c("primary") : root.c("on_surface"); leftPadding: 8 * root.s }
                            background: Rectangle { radius: 12 * root.s; color: parent.highlighted ? root.c("secondary_container") : "transparent" }
                            onTriggered: { root.sessionIndex = index; sessionName.text = name; password.forceActiveFocus() }
                            Component.onCompleted: if (index === root.sessionIndex) sessionName.text = name
                        }
                    }
                }
            }

            Chip {
                icon: "keyboard"
                visible: keyboard.layouts.length > 1
                label: keyboard.layouts.length > 0 ? keyboard.layouts[keyboard.currentLayout].shortName.toUpperCase() : ""
                onClicked: { keyboard.currentLayout = (keyboard.currentLayout + 1) % keyboard.layouts.length; password.forceActiveFocus() }
            }
        }

        Row {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 12 * root.s
            IconButton { icon: "bedtime"; tip: "Сон"; visible: sddm.canSuspend; onClicked: sddm.suspend() }
            IconButton { icon: "restart_alt"; tip: "Перезагрузка"; visible: sddm.canReboot; onClicked: sddm.reboot() }
            IconButton { icon: "power_settings_new"; tip: "Выключение"; visible: sddm.canPowerOff; onClicked: sddm.powerOff() }
        }
    }

    Component.onCompleted: {
        appear = 1
        // реальное имя последнего пользователя
        for (var i = 0; i < userModel.count; i++) {
            var idx = userModel.index(i, 0)
            if (userModel.data(idx, Qt.UserRole + 1) === root.userName) {
                root.userIndex = i
                root.realName = userModel.data(idx, Qt.UserRole + 2) || ""
            }
        }
        if (!root.userName && userModel.count > 0) {
            var first = userModel.index(0, 0)
            root.userName = userModel.data(first, Qt.UserRole + 1)
            root.realName = userModel.data(first, Qt.UserRole + 2) || ""
        }
        password.forceActiveFocus()
    }
}
