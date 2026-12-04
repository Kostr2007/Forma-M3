import QtQuick
import QtQuick.Controls

Window {
    id: win
    width: 485; height: 390
    minimumWidth: 485; minimumHeight: 390
    maximumWidth: 485; maximumHeight: 390
    visible: true
    title: "Forma M3 — питание (демо)"
    color: "#f9fbf5"
    flags: Qt.Dialog
    property color surface: "#f9fbf5"
    property color layer: "#e4ebdf"
    property color ink: "#172119"
    property color muted: "#465848"
    property color accent: "#bbf482"
    property color accentInk: "#16250e"
    property color edge: "#cad7c7"
    property var choices: [
        { action: "power", title: "Выключение", hint: "Завершить сеанс" },
        { action: "restart", title: "Перезагрузка", hint: "Запустить заново" },
        { action: "sleep", title: "Сон", hint: "Сохранить сеанс" },
        { action: "lock", title: "Блокировка", hint: "Закрыть доступ" }
    ]
    property int selected: 0
    property bool confirmation: false
    property bool reduced: false
    property bool movingCarrier: false
    property real timeMs: 250
    property var fromPose: null
    property var toPose: null
    property string lastMockAction: ""
    property real curve: confirmation
                         ? ease(Math.max(0, Math.min(1, (timeMs-40)/187.5)))
                         : Math.max(0, Math.min(1, timeMs/200))
    property real labelCurve: confirmation ? Math.min(1, timeMs/35)
                                            : Math.max(0, (timeMs-200)/50)
    readonly property var pose: {
        if (!fromPose || !toPose) return poseFor(confirmation)
        const nudge = confirmation
                      ? Math.sign(toPose.x-fromPose.x)*Math.min(3, Math.abs(toPose.x-fromPose.x))
                      : 0
        const anchoredX = fromPose.x + nudge
        const approach = confirmation && timeMs < 40
                         ? blend(fromPose.x, anchoredX, timeMs/40)
                         : blend(anchoredX, toPose.x, curve)
        return {
            x: approach, y: blend(fromPose.y, toPose.y, curve),
            w: blend(fromPose.w, toPose.w, curve), h: blend(fromPose.h, toPose.h, curve),
            radii: fromPose.radii.map((r, i) => [blend(r[0], toPose.radii[i][0], curve),
                                                    blend(r[1], toPose.radii[i][1], curve)]),
            icon: blend(fromPose.icon, toPose.icon, curve), size: blend(fromPose.size, toPose.size, curve),
            label: confirmation ? blend(fromPose.label, 0, labelCurve)
                                : blend(Math.max(0, fromPose.label*(1-timeMs/5)), toPose.label, labelCurve),
            tone: blend(fromPose.tone, toPose.tone, ease(Math.min(1, timeMs/150)))
        }
    }

    function wouldCover(x, y, w, h) {
        const c = pose
        return movingCarrier && c.x < x+w && c.x+c.w > x && c.y < y+h && c.y+c.h > y
    }
    function blend(a, b, t) { return a + (b - a) * t }
    // CSS cubic-bezier(.16,.68,.28,1) evaluated on normalized elapsed time.
    function ease(t) {
        if (t <= 0 || t >= 1) return t
        let lo = 0, hi = 1, p = t
        for (let i = 0; i < 16; ++i) {
            p = (hi + lo) / 2
            let q = 1 - p
            let x = 3*q*q*p*.16 + 3*q*p*p*.28 + p*p*p
            if (x < t) lo = p; else hi = p
        }
        let q = 1 - p
        return 3*q*q*p*.68 + 3*q*p*p + p*p*p
    }
    function columnX(index) { return 22 + (index % 2)*224 }
    function rowY(index) { return 124 + Math.floor(index/2)*75 }
    function poseFor(next, sampleOnly) {
        const x = columnX(selected), y = rowY(selected)
        if (next) return { x: x+74.5, y, w: 68, h: 68, radii: [[0,.40],[0,.58],[0,.40],[0,.55]], icon: 21.5, size: 25, label: 0, tone: 1 }
        return { x, y, w: 217, h: 68, radii: Array(4).fill([sampleOnly ? 18 : 26, 0]),
                 icon: 17.5, size: 21, label: 1, tone: sampleOnly ? 0 : 1 }
    }
    // CSS resolves percentages independently against width/height, then scales
    // all eight used radii together if any adjacent pair exceeds its side.
    function usedRadii(w, h, radii) {
        const x = radii.map(r => r[0] + r[1]*w), y = radii.map(r => r[0] + r[1]*h)
        const k = Math.min(1, w/(x[0]+x[1]), w/(x[2]+x[3]), h/(y[0]+y[3]), h/(y[1]+y[2]))
        return x.map((v, i) => [k*v, k*y[i]])
    }
    function carrierColor(t) {
        return Qt.rgba(blend(layer.r, accent.r, t), blend(layer.g, accent.g, t),
                       blend(layer.b, accent.b, t), 1)
    }
    function setFocus() {
        if (confirmation) backButton.forceActiveFocus(Qt.TabFocusReason)
        else grid.itemAt(selected)?.forceActiveFocus(Qt.TabFocusReason)
    }
    function move(next) {
        if (next === confirmation) return
        const current = movingCarrier ? pose : poseFor(confirmation)
        tween.stop()
        fromPose = current
        confirmation = next
        toPose = poseFor(next)
        timeMs = 0
        movingCarrier = !reduced
        setFocus()
        if (!reduced) tween.restart()
        else timeMs = 250
    }
    function sample(ms, reverse, index) {
        tween.stop()
        selected = index
        fromPose = poseFor(reverse, true)
        confirmation = !reverse
        toPose = poseFor(confirmation, true)
        timeMs = reduced ? 250 : ms
        movingCarrier = !reduced && ms < 250
        setFocus()
    }
    function report() {
        const f = win.activeFocusItem
        return JSON.stringify({ view: confirmation ? "confirm" : "power", t: timeMs,
            pose: movingCarrier ? pose : poseFor(confirmation),
            usedRadii: win.usedRadii(pose.w, pose.h, pose.radii), active: f ? f.objectName : "",
            carrying: movingCarrier, labelOpacity: carrierLabel.opacity, decisionY: decisionText.y, mock: lastMockAction })
    }
    function activateMock() {
        lastMockAction = choices[selected].action
        console.info("preview-only:" + lastMockAction)
        move(false)
    }
    function step(index, key) {
        if (movingCarrier) return
        const target = key === Qt.Key_Left ? index-1 : key === Qt.Key_Right ? index+1 :
                       key === Qt.Key_Up ? index-2 : index+2
        if (target >= 0 && target < 4 &&
                (!(key === Qt.Key_Left || key === Qt.Key_Right) || Math.floor(index/2) === Math.floor(target/2))) {
            selected = target
            setFocus()
        }
    }
    onActiveChanged: if (active && !activeFocusItem) setFocus()
    Component.onCompleted: Qt.callLater(setFocus)
    Shortcut { sequence: "Escape"; onActivated: { if (win.confirmation) win.move(false); else if (!win.movingCarrier) win.close() } }
    Shortcut { sequence: "F8"; onActivated: console.info("forma-state:" + win.report()) }

    NumberAnimation {
        id: tween; target: win; property: "timeMs"; from: 0; to: 250; duration: 250
        onFinished: win.movingCarrier = false
    }

    component Contour: Canvas {
        property var radii: [[0,0],[0,0],[0,0],[0,0]]
        property color tint: win.accent
        onRadiiChanged: requestPaint()
        onTintChanged: requestPaint()
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onPaint: {
            const c = getContext("2d"); c.reset(); c.clearRect(0,0,width,height)
            const a = radii[0], b = radii[1], d = radii[2], e = radii[3]
            const w = width, h = height, k = .5522847498307936
            c.fillStyle = tint; c.beginPath()
            c.moveTo(a[0],0); c.lineTo(w-b[0],0)
            c.bezierCurveTo(w-b[0]+k*b[0],0,w,b[1]-k*b[1],w,b[1]); c.lineTo(w,h-d[1])
            c.bezierCurveTo(w,h-d[1]+k*d[1],w-d[0]+k*d[0],h,w-d[0],h); c.lineTo(e[0],h)
            c.bezierCurveTo(e[0]-k*e[0],h,0,h-e[1]+k*e[1],0,h-e[1]); c.lineTo(0,a[1])
            c.bezierCurveTo(0,a[1]-k*a[1],a[0]-k*a[0],0,a[0],0)
            c.closePath(); c.fill()
        }
    }

    component Glyph: Canvas {
        property string action: "power"
        property color tint: win.ink
        onActionChanged: requestPaint()
        onTintChanged: requestPaint()
        onPaint: {
            const c = getContext("2d"); c.reset(); c.clearRect(0,0,width,height)
            c.scale(width/24,height/24); c.strokeStyle=tint; c.lineWidth=1.65; c.lineCap="round"
            c.lineJoin="round"; c.beginPath()
            if (action === "power") {
                c.arc(12,12,7,-0.83,4.0); c.moveTo(12,3); c.lineTo(12,11)
            } else if (action === "restart") {
                c.arc(12,12,7,-0.83,4.7); c.moveTo(18,3); c.lineTo(18,8); c.lineTo(13,8)
            } else if (action === "sleep") {
                c.moveTo(14.5,4.3); c.bezierCurveTo(8,3,3,10,7,16)
                c.bezierCurveTo(11,22,18,19,20,13); c.bezierCurveTo(15,16,10,11,14.5,4.3)
            } else {
                c.rect(6,10,12,10); c.moveTo(8.5,10); c.lineTo(8.5,7); c.arc(12,7,3.5,Math.PI,0); c.lineTo(15.5,10)
            }
            c.stroke()
        }
    }
    component Caption: Text {
        color: win.muted
        font.pixelSize: 10
        font.weight: Font.Bold
        font.letterSpacing: 1.8
    }
    component Pill: Button {
        id: control
        property bool mainAction: false
        width: implicitWidth; height: 42
        implicitWidth: pillLabel.implicitWidth + 30
        padding: 0
        background: Rectangle {
            radius: 21
            color: control.mainAction ? win.accent : win.layer
            border.width: control.activeFocus ? 2 : 0
            border.color: win.ink
        }
        contentItem: Text {
            id: pillLabel
            text: control.text
            color: control.mainAction ? win.accentInk : win.ink
            horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
            font.pixelSize: 14; font.weight: Font.DemiBold
        }
        Keys.onReturnPressed: e => { if (!e.isAutoRepeat) clicked(); e.accepted = true }
        Keys.onEnterPressed: e => { if (!e.isAutoRepeat) clicked(); e.accepted = true }
    }
    Rectangle {
        anchors.fill: parent; radius: 32; color: win.surface
        border.color: win.edge; border.width: 1
        Text {
            x: 22; y: 36
            text: win.confirmation ? win.choices[win.selected].title + "?" : "Питание"
            color: win.ink; font.pixelSize: 29; font.bold: true
        }
        Caption { x: 22; y: 22; text: win.confirmation ? "03 / ПОДТВЕРЖДЕНИЕ" : "03 / СЕАНС" }
        Pill {
            id: topButton; objectName: "topBackOrClose"
            x: parent.width - 64; y: 22; width: 42
            text: win.confirmation ? "‹" : "×"
            Accessible.name: win.confirmation ? "Назад" : "Закрыть"
            onClicked: if (win.confirmation) win.move(false); else win.close()
        }
        Item {
            anchors.fill: parent; visible: !win.confirmation; enabled: visible
            Text { x: 22; y: 82; visible: !win.wouldCover(x, y, width, height); text: "Что сделать с текущим сеансом?"; color: win.muted; font.pixelSize: 15 }
            Repeater {
                id: grid
                model: win.choices
                delegate: Button {
                    id: tile
                    required property var modelData
                    required property int index
                    objectName: modelData.action
                    text: modelData.title
                    Accessible.description: modelData.hint
                    x: win.columnX(index); y: win.rowY(index); width: 217; height: 68
                    property bool hideVisual: win.selected === index && win.movingCarrier
                    property bool occluded: win.selected !== index && win.wouldCover(x, y, width, height)
                    opacity: hideVisual || occluded ? 0 : 1
                    enabled: !occluded
                    background: Rectangle { radius: tile.activeFocus ? 26 : 18; color: tile.activeFocus ? win.accent : win.layer }
                    contentItem: Item {
                        Rectangle { x: 5; y: 6; width: 32; height: 32; radius: 16; color: win.surface }
                        Glyph { x: 12; y: 13; width: 18; height: 18; action: tile.modelData.action }
                        Text { x: 48; y: 7; text: tile.modelData.title; color: win.ink; font.pixelSize: 14; font.weight: Font.DemiBold }
                        Text { x: 48; y: 27; text: tile.modelData.hint; color: win.muted; font.pixelSize: 10 }
                    }
                    onActiveFocusChanged: if (activeFocus && !win.confirmation && !win.movingCarrier) win.selected = index
                    onClicked: { win.selected = index; win.move(true) }
                    Keys.onPressed: e => {
                        if ([Qt.Key_Left, Qt.Key_Right, Qt.Key_Up, Qt.Key_Down].includes(e.key)) {
                            win.step(index, e.key); e.accepted = true
                        } else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) {
                            if (!e.isAutoRepeat) tile.clicked()
                            e.accepted = true
                        }
                    }
                }
            }
        }
        Item {
            anchors.fill: parent; visible: win.confirmation; enabled: visible
            Contour {
                x: win.columnX(win.selected) + 74.5; y: win.rowY(win.selected); width: 68; height: 68
                radii: win.usedRadii(width, height, win.poseFor(true).radii)
                visible: !win.movingCarrier
                Glyph { anchors.centerIn: parent; width: 25; height: 25; action: win.choices[win.selected].action; tint: win.accentInk }
            }
            Text {
                id: decisionText
                x: 22; y: 280; width: parent.width-44
                text: "В этом макете действие не будет выполнено на компьютере."
                color: win.muted; font.pixelSize: 15; wrapMode: Text.Wrap
            }
            Row {
                x: 22; y: 319; spacing: 8
                Pill { id: backButton; objectName: "back"; text: "Назад"; onClicked: win.move(false) }
                Pill { objectName: "confirm"; text: "Подтвердить в макете"; mainAction: true; onClicked: win.activateMock() }
            }
        }
        Item {
            id: carrier; objectName: "carrier"
            // Decorative only; it has no pointer handler or accessible action.
            Accessible.ignored: true
            visible: win.movingCarrier
            z: 2; clip: true
            x: win.pose.x; y: win.pose.y; width: win.pose.w; height: win.pose.h
            Contour {
                anchors.fill: parent
                radii: win.usedRadii(width, height, win.pose.radii)
                tint: win.carrierColor(win.pose.tone)
            }
            Glyph { x: win.pose.icon; anchors.verticalCenter: parent.verticalCenter; width: win.pose.size; height: width; action: win.choices[win.selected].action; tint: win.accentInk }
            Text {
                id: carrierLabel
                x: 54; anchors.verticalCenter: parent.verticalCenter
                text: win.choices[win.selected].title; color: win.accentInk
                opacity: win.pose.label * Math.max(0, Math.min(1, (carrier.width-x-8-implicitWidth)/25))
                font.pixelSize: 14; font.weight: Font.DemiBold
            }
        }
    }
}
