import QtQuick
import QtQuick.Controls

Window {
    id: win
    width: 670; height: 565
    minimumWidth: 390; minimumHeight: 470
    visible: true; flags: Qt.Dialog
    title: "Forma M3 — приложения (демо)"
    color: "#f7faf1"
    property color surface: "#f7faf1"
    property color layer: "#e7eee1"
    property color well: "#edf2e8"
    property color ink: "#172119"
    property color muted: "#465848"
    property color line: "#cfdbcc"
    property color accent: "#bbf482"
    property color accentInk: "#16250e"
    property bool reduced: false
    property string initialQuery: ""
    property int selected: 0
    property int columns: width >= 820 ? 3 : 2
    property real timeMs: 220
    property string direction: "none"
    property string mockId: ""
    property string mockTitle: ""
    property int resultCount: catalog.results.length
    property var badgeColors: ["#cadfac", "#c5e0d1", "#d9d3f0", "#f7dbc0", "#d9e4f6", "#f0d7df"]
    property real impulse: reduced || direction === "none" ? 0
        : timeMs <= 56 ? 4 + 6*Math.sin(Math.PI*timeMs/112)
        : Math.max(0, 10*Math.pow(1-(timeMs-56)/164, 2))

    function radiusSet() {
        const d = direction.split("-")
        const dx = (d.includes("right") ? 1 : 0)-(d.includes("left") ? 1 : 0)
        const dy = (d.includes("down") ? 1 : 0)-(d.includes("up") ? 1 : 0)
        const norm = Math.abs(dx)+Math.abs(dy)
        const corners = [[-1,-1],[1,-1],[1,1],[-1,1]]
        return corners.map(c => 21.5+(norm ? (-c[0]*dx-c[1]*dy)/norm*impulse : 0))
    }
    function navigate(set, vector) {
        if (catalog.pending || set < 0 || set >= resultCount) return
        selected = set
        direction = vector || "none"
        motion.stop()
        timeMs = reduced || !vector ? 220 : 0
        if (!reduced && vector) motion.restart()
        grid.forceActiveFocus(Qt.TabFocusReason)
        grid.positionViewAtIndex(set, GridView.Contain)
    }
    function step(key) {
        const col = selected % columns
        const offsets = {[Qt.Key_Left]: [-1,"left"], [Qt.Key_Right]: [1,"right"],
                         [Qt.Key_Up]: [-columns,"up"], [Qt.Key_Down]: [columns,"down"]}
        if (!(key in offsets)) return false
        if ((key === Qt.Key_Left && col === 0) || (key === Qt.Key_Right && col === columns-1)) return true
        const [delta, vector] = offsets[key]
        navigate(selected + delta, vector)
        return true
    }
    function activate(index) {
        if (!catalog.ready || catalog.pending || index < 0 || index >= resultCount) return
        const result = catalog.results[index]
        mockId = result.id
        mockTitle = result.name
        console.info("forma-launcher-mock:" + mockId)
        acknowledge.restart()
    }
    function sample(ms, vector) {
        motion.stop()
        direction = vector
        timeMs = reduced ? 220 : ms
        selected = Math.min(resultCount-1, (vector.includes("down") ? columns : 0) + (vector.includes("right") ? 1 : 0))
        if (selected >= 0) {
            grid.forceActiveFocus(Qt.TabFocusReason)
            grid.positionViewAtIndex(selected, GridView.Contain)
        }
    }
    function report() {
        const result = catalog.results[selected]
        const item = grid.currentItem
        return JSON.stringify({ready: catalog.ready, pending: catalog.pending, count: resultCount, query: search.text,
            selected: result ? result.id : "", ids: catalog.results.map(app => app.id), mock: mockId, focus: search.activeFocus ? "search" : grid.activeFocus ? "grid" : "",
            direction, t: timeMs, impulse, radii: radiusSet(), reduced, width: win.width, cols: columns,
            focusRect: item && grid.activeFocus ? {w:item.width,h:item.height,iconX:item.badgeX,iconRight:item.badgeRight,
                labelX:item.labelX,labelRight:item.labelRight,
                clip:item.labelRight>item.width || item.badgeRight>item.width} : null})
    }
    function resetFilter() {
        selected = 0
        direction = "none"; timeMs = 220
        mockTitle = ""
        catalog.search(search.text)
    }

    Connections {
        target: catalog
        function onResultsChanged() {
            if (win.selected < 0 || win.selected >= win.resultCount) win.selected = 0
            if (win.resultCount === 0 && grid.activeFocus) search.forceActiveFocus(Qt.TabFocusReason)
        }
    }
    Component.onCompleted: {
        search.text = initialQuery
        search.forceActiveFocus()
    }
    onActiveChanged: if (active && !activeFocusItem) search.forceActiveFocus()
    NumberAnimation { id: motion; target: win; property: "timeMs"; from: 0; to: 220; duration: 220 }
    Timer { id: acknowledge; interval: 2800; onTriggered: win.mockTitle = "" }
    Shortcut {
        sequence: "Escape"
        onActivated: {
            if (grid.activeFocus) search.forceActiveFocus(Qt.BacktabFocusReason)
            else if (search.text.length) { search.text = ""; search.forceActiveFocus() }
            else win.close()
        }
    }
    Shortcut { sequence: "F8"; onActivated: console.info("forma-launcher-state:" + win.report()) }

    component SearchLens: Canvas {
        property color tint: win.muted
        onPaint: {
            const c=getContext("2d"); c.reset(); c.clearRect(0,0,width,height)
            c.scale(width/24,height/24); c.strokeStyle=tint; c.lineWidth=1.8; c.lineCap="round"
            c.beginPath(); c.arc(10.5,10.5,5.5,0,2*Math.PI); c.moveTo(14.5,14.5); c.lineTo(19.5,19.5); c.stroke()
        }
    }
    component AppGlyph: Canvas {
        property string appId
        onAppIdChanged: requestPaint()
        onPaint: {
            const c=getContext("2d"); c.reset(); c.clearRect(0,0,width,height)
            c.scale(width/24,height/24); c.strokeStyle=win.ink
            c.lineWidth=1.6; c.lineCap="round"; c.lineJoin="round"
            const move=(x,y)=>c.moveTo(x,y), line=(x,y)=>c.lineTo(x,y)
            function circle(x,y,r) { move(x+r,y); c.arc(x,y,r,0,Math.PI*2) }
            c.beginPath()
            switch (appId) {
            case "browser":
                circle(12,12,8); move(4,12); line(20,12)
                move(12,4); c.bezierCurveTo(7,7,7,17,12,20)
                c.bezierCurveTo(17,17,17,7,12,4); break
            case "images":
                c.rect(4,5,16,14); circle(9,9,1.3); move(5,16); line(9,12); line(12,15)
                line(16,10); line(20,15); break
            case "calendar":
                c.rect(4,6,16,14); move(4,10); line(20,10); move(8,4); line(8,8)
                move(16,4); line(16,8); c.rect(9,13,3,3); break
            case "calculator":
                c.rect(6,4,12,16); move(9,8); line(15,8)
                for (const y of [12,16]) for (const x of [9,12,15]) { move(x,y); line(x+.2,y) }
                break
            case "music":
                move(10,17); line(10,6); line(19,4); line(19,15); move(10,10); line(19,8)
                circle(7.7,17,2.2); circle(16.7,15,2.2); break
            case "settings":
                circle(12,12,2.8)
                for (let i=0; i<16; i++) {
                    const a=Math.PI*i/8, r=i%2 ? 6.1 : 8.7
                    if (i===0) move(12+r,12)
                    else line(12+Math.cos(a)*r,12+Math.sin(a)*r)
                }
                c.closePath(); break
            case "power":
                move(12,3); line(12,11); move(15.9,6.1)
                c.arc(12,12,7,-.99,4.14); break
            case "editor":
                move(5,19); line(6.5,14); line(16.5,4); line(20,7.5); line(10,17.5)
                line(5,19); move(14.5,6); line(18,9.5); break
            case "terminal":
                c.rect(4,5,16,14); move(8,9); line(11,12); line(8,15); move(13,15); line(16,15); break
            case "files":
                move(4,19); line(4,6); line(10,6); line(12,8); line(20,8); line(20,19); c.closePath(); break
            default:
                c.rect(5,5,14,14); move(5,10); line(19,10); break
            }
            c.stroke()
        }
    }

    component FocusForm: Canvas {
        property var corners: win.radiusSet()
        onCornersChanged: requestPaint()
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onPaint: {
            const c=getContext("2d"); c.reset(); c.clearRect(0,0,width,height)
            const a=corners[0], b=corners[1], d=corners[2], e=corners[3]
            const w=width-3, h=height-3
            c.translate(1.5,1.5)
            c.beginPath(); c.moveTo(a,0); c.lineTo(w-b,0); c.arcTo(w,0,w,b,b)
            c.lineTo(w,h-d); c.arcTo(w,h,w-d,h,d); c.lineTo(e,h); c.arcTo(0,h,0,h-e,e)
            c.lineTo(0,a); c.arcTo(0,0,a,0,a); c.closePath()
            c.fillStyle=win.accent; c.fill()
            c.strokeStyle=win.accentInk; c.lineWidth=2; c.stroke()
        }
    }

    Rectangle {
        anchors.fill: parent; radius: 32; color: win.surface
        border.color: win.line; border.width: 1
        Rectangle {
            x: 24; y: 22; width: 29; height: 29; radius: 10; color: win.accent
            Text { anchors.centerIn: parent; text: "✦"; color: win.accentInk; font.pixelSize: 20; font.bold: true }
        }
        Text { x: 64; y: 23; text: "FORMA / ПУСК"; font.pixelSize: 11; font.bold: true; font.letterSpacing: 1.8; color: win.muted }
        Text { x: 64; y: 41; text: "Приложения"; font.pixelSize: 33; font.bold: true; color: win.ink }
        Button {
            id: closeButton
            anchors.right: parent.right; anchors.rightMargin: 24; y: 27; width: 42; height: 42
            Accessible.name: "Закрыть"
            text: "×"; activeFocusOnTab: false
            background: Rectangle { radius: 21; color: closeButton.hovered ? win.line : win.layer }
            contentItem: Text { text: closeButton.text; color: win.ink; font.pixelSize: 22; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter }
            onClicked: win.close()
        }

        TextField {
            id: search; objectName: "search"
            x: 24; y: 95; width: parent.width-48; height: 52
            leftPadding: 45; rightPadding: 15
            Accessible.name: "Поиск приложений"
            placeholderText: "Поиск приложений…"
            placeholderTextColor: win.muted
            color: win.ink; font.pixelSize: 16
            verticalAlignment: TextInput.AlignVCenter
            selectByMouse: true
            background: Rectangle { radius: 25; color: win.well; border.width: search.activeFocus ? 2 : 1; border.color: search.activeFocus ? win.accentInk : win.line }
            SearchLens { x: 14; anchors.verticalCenter: parent.verticalCenter; width: 22; height: 22 }
            onTextChanged: win.resetFilter()
            Keys.onPressed: e => {
                if (e.key === Qt.Key_Down && win.resultCount) { win.navigate(0, null); e.accepted=true }
                else if (e.key === Qt.Key_Tab && win.resultCount) { win.navigate(win.selected, null); e.accepted=true }
                else if ((e.key === Qt.Key_Enter || e.key === Qt.Key_Return) && !e.isAutoRepeat) {
                    win.activate(win.selected); e.accepted=true
                }
            }
        }
        Text {
            x: 24; y: 167; color: win.muted; font.pixelSize: 11; font.bold: true; font.letterSpacing: 1.4
            text: search.text.length ? "РЕЗУЛЬТАТЫ" : "КАТАЛОГ"
        }
        Text {
            anchors.right: parent.right; anchors.rightMargin: 24; y: 167
            font.pixelSize: 11; font.bold: true; color: win.muted
            text: !catalog.ready ? "ИНДЕКСИРУЕМ" : catalog.pending ? "ИЩЕМ" : String(win.resultCount).padStart(2,"0") + " / ДЕМО"
            Accessible.name: !catalog.ready ? "Индексируем приложения" : catalog.pending ? "Ищем приложения" : "Количество приложений: " + win.resultCount
        }

        GridView {
            id: grid; objectName: "grid"
            x: 24; y: 196; width: parent.width-48; height: parent.height-y-73
            cellWidth: width/win.columns; cellHeight: 75
            clip: true; boundsBehavior: Flickable.StopAtBounds
            model: catalog.results
            currentIndex: win.selected
            activeFocusOnTab: true
            keyNavigationEnabled: false
            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
            Keys.onPressed: e => {
                if (win.step(e.key)) { e.accepted=true; return }
                if (e.key === Qt.Key_Backtab || e.key === Qt.Key_Tab) {
                    search.forceActiveFocus(Qt.BacktabFocusReason); e.accepted=true; return
                }
                if (e.key === Qt.Key_Enter || e.key === Qt.Key_Return || e.key === Qt.Key_Space) {
                    if (!e.isAutoRepeat) win.activate(win.selected)
                    e.accepted=true
                } else if (e.text.length && e.text.charCodeAt(0)>=32 && !(e.modifiers&(Qt.ControlModifier|Qt.AltModifier|Qt.MetaModifier))) {
                    search.forceActiveFocus(Qt.TabFocusReason)
                    search.insert(search.cursorPosition,e.text); e.accepted = true
                }
            }
            delegate: Item {
                id: tile
                required property var modelData
                required property int index
                width: grid.cellWidth-8; height: 67
                readonly property bool focused: grid.activeFocus && index === win.selected
                readonly property real badgeX: badge.x
                readonly property real badgeRight: badge.x + badge.width
                readonly property real labelX: labelStack.x
                readonly property real labelRight: labelStack.x + labelStack.width
                Accessible.role: Accessible.Button
                Accessible.name: modelData.name
                Accessible.description: modelData.comment
                Accessible.focusable: !catalog.pending
                Accessible.focused: focused
                Accessible.onPressAction: { win.navigate(index, null); win.activate(index) }

                Rectangle {
                    anchors.fill: parent; radius: 19
                    color: pointer.containsMouse && !catalog.pending ? win.line : win.layer
                    visible: !tile.focused
                }
                Loader { anchors.fill: parent; active: tile.focused; sourceComponent: FocusForm {} }
                Rectangle {
                    id: badge
                    x: 15; width: 39; height: 39; radius: 14
                    anchors.verticalCenter: parent.verticalCenter
                    color: tile.focused ? win.surface : win.badgeColors[tile.index%win.badgeColors.length]
                    AppGlyph { anchors.centerIn: parent; width: 23; height: 23; appId: tile.modelData.id }
                }
                Column {
                    id: labelStack
                    x: 68; width: parent.width-x-13; anchors.verticalCenter: parent.verticalCenter; spacing: 3
                    Text { width: parent.width; text: tile.modelData.name; textFormat: Text.PlainText; color: win.ink; elide: Text.ElideRight; font.pixelSize: 15; font.bold: true }
                    Text { width: parent.width; text: tile.modelData.comment; textFormat: Text.PlainText; color: win.muted; elide: Text.ElideRight; font.pixelSize: 11 }
                }
                MouseArea {
                    id: pointer
                    anchors.fill: parent; hoverEnabled: true; enabled: !catalog.pending
                    onClicked: { win.navigate(tile.index, null); win.activate(tile.index) }
                }
            }
        }
        Column {
            anchors.horizontalCenter: parent.horizontalCenter
            y: 248; spacing: 8; visible: win.resultCount === 0
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: !catalog.ready ? "Готовим каталог" : catalog.pending ? "Ищем приложения" : "Ничего не найдено"; color: win.ink; font.pixelSize: 22; font.bold: true }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: !catalog.ready ? "Поиск уже доступен." : catalog.pending ? "Уточняем результаты." : "Попробуйте другое название."; color: win.muted; font.pixelSize: 13 }
        }
        Rectangle {
            x: 24; width: parent.width-48; height: 1; y: parent.height-63; color: win.line
        }
        Text {
            x: 24; y: parent.height-47; width: parent.width-48
            text: win.mockTitle ? win.mockTitle + " · только демонстрация" : "↑↓←→ Выбор   Enter Демо   Esc Назад"
            textFormat: Text.PlainText; elide: Text.ElideRight
            font.pixelSize: 12; color: win.muted
        }
    }
}
