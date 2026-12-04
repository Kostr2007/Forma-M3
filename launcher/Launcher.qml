import QtQuick
import QtQuick.Controls
import "DropContour.js" as Drop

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
    property bool lab: false
    property bool firstFrameSeen: false
    property bool closingPreview: false
    property real panelProgress: reduced || lab ? 1 : 0
    property real resultsProgress: 1
    property bool travelling: false
    property real travelLead: 0
    property point travelStart: Qt.point(0,0)
    property point travelEnd: Qt.point(0,0)
    property point paintedCarrier: Qt.point(0,0)
    property var paintedCorners: []
    property var paintedWake: [0, 0]
    property var morphFromWake: []
    readonly property var wake: {
        if (reduced || (!travelling && !lab)) return [0, 0]
        const v = Drop.wake(direction, timeMs, 67)
        if (morphFromWake.length !== 2 || timeMs >= 50) return v
        const t = timeMs / 50
        const blend = t*t*(3-2*t)
        return [morphFromWake[0]+(v[0]-morphFromWake[0])*blend,
                morphFromWake[1]+(v[1]-morphFromWake[1])*blend]
    }
    property var morphFromCorners: []
    readonly property real travelProgress: travelLead+(1-travelLead)*(1-Math.pow(1-Math.min(1,timeMs/190),3))
    readonly property point carrierPosition: travelling
        ? Qt.point(travelStart.x+(travelEnd.x-travelStart.x)*travelProgress,
                   travelStart.y+(travelEnd.y-travelStart.y)*travelProgress)
        : tilePoint(selected)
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
        const shape = corners.map(c => 21.5+(norm ? (-c[0]*dx-c[1]*dy)/norm*impulse : 0))
        const blend = Math.min(1,timeMs/38)
        return morphFromCorners.length === 4 && blend < 1
            ? shape.map((r,i) => morphFromCorners[i]+(r-morphFromCorners[i])*blend)
            : shape
    }
    function tilePoint(index) {
        const node = grid.itemAtIndex(index)
        return node ? Qt.point(node.x,node.y)
                    : Qt.point((index%columns)*grid.cellWidth,grid.originY+Math.floor(index/columns)*grid.cellHeight)
    }
    function stopCarrier() {
        motion.stop()
        travelling = false
        morphFromCorners = []
        morphFromWake = []
        direction = "none"
        timeMs = 220
    }
    function navigate(set, vector) {
        if (closingPreview || catalog.pending || set < 0 || set >= resultCount) return
        const hasGridFocus = grid.activeFocus
        const continuing = travelling && hasGridFocus
        // QPointF properties are live value wrappers in QML; copy the scalar
        // coordinates before selected changes underneath the wrapper.
        const oldX = continuing ? paintedCarrier.x : carrierPosition.x
        const oldY = continuing ? paintedCarrier.y : carrierPosition.y
        const lastCorners = continuing ? paintedCorners : []
        const lastWake = continuing ? [paintedWake[0], paintedWake[1]] : []
        const previous = selected
        motion.stop()
        travelling = false
        selected = set
        direction = vector || "none"
        morphFromCorners = lastCorners
        morphFromWake = lastWake
        timeMs = reduced || !vector ? 220 : 0
        grid.forceActiveFocus(Qt.TabFocusReason)
        grid.positionViewAtIndex(set, GridView.Contain)
        if (!reduced && vector) {
            travelStart = Qt.point(oldX,oldY)
            travelEnd = tilePoint(set)
            travelLead = continuing ? 0 : .065
            travelling = hasGridFocus && previous !== set
            paintedCarrier = Qt.point(oldX,oldY)
            paintedCorners = lastCorners.length ? lastCorners : radiusSet()
            paintedWake = lastWake.length ? lastWake : [wake[0], wake[1]]
            motion.restart()
        }
    }
    function closePreview() {
        if (closingPreview) return
        closingPreview = true
        intro.stop()
        if (reduced || lab || panelProgress < .03) close()
        else outro.restart()
    }
    function panelOffset() {
        // The small spatial overshoot is independent of monotonic opacity.
        // It is our desktop motion curve, not a Google spring token.
        if (closingPreview) return 15*(1-panelProgress)
        if (panelProgress <= .86) return 15*(1-panelProgress/.86)
        return -1.2*Math.sin(Math.PI*(panelProgress-.86)/.14)
    }
    function revealResults() {
        if (reduced || lab || !firstFrameSeen || closingPreview) return
        reveal.stop()
        resultsProgress = 0
        reveal.restart()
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
        if (closingPreview || !catalog.ready || catalog.pending || index < 0 || index >= resultCount) return
        const result = catalog.results[index]
        mockId = result.id
        mockTitle = result.name
        console.info("forma-launcher-mock:" + mockId)
        acknowledge.restart()
    }
    function sample(ms, vector) {
        stopCarrier()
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
            lab, firstFrameSeen, panelProgress, resultsProgress, closingPreview,
            travelling, carrierX:carrierPosition.x, carrierY:carrierPosition.y,
            wakeX:wake[0], wakeY:wake[1], paintedWakeX:paintedWake[0], paintedWakeY:paintedWake[1],
            paintedCarrierX:paintedCarrier.x, paintedCarrierY:paintedCarrier.y,
            travelStartX:travelStart.x, travelStartY:travelStart.y,
            travelEndX:travelEnd.x, travelEndY:travelEnd.y,
            focusRect: item && grid.activeFocus ? {w:item.width,h:item.height,iconX:item.badgeX,iconRight:item.badgeRight,
                labelX:item.labelX,labelRight:item.labelRight,
                clip:item.labelRight>item.width || item.badgeRight>item.width} : null})
    }
    function resetFilter() {
        selected = 0
        stopCarrier()
        mockTitle = ""
        catalog.search(search.text)
    }

    Connections {
        target: catalog
        function onResultsChanged() {
            win.stopCarrier()
            win.revealResults()
            if (win.selected < 0 || win.selected >= win.resultCount) win.selected = 0
            if (win.resultCount === 0 && grid.activeFocus) search.forceActiveFocus(Qt.TabFocusReason)
        }
    }
    Component.onCompleted: {
        search.text = initialQuery
        search.forceActiveFocus()
    }
    onActiveChanged: if (active && !activeFocusItem) search.forceActiveFocus()
    onColumnsChanged: if (grid) stopCarrier()
    onWidthChanged: if (grid) stopCarrier()
    onFrameSwapped: {
        if (travelling) {
            paintedCarrier = carrierPosition
            paintedCorners = radiusSet()
            paintedWake = [wake[0], wake[1]]
        }
        if (!firstFrameSeen) {
            firstFrameSeen = true
            if (!reduced && !lab && !closingPreview) Qt.callLater(() => {
                if (!closingPreview) intro.start()
            })
        }
    }
    onClosing: event => {
        if (closingPreview) return
        if (reduced || lab || panelProgress < .03) {
            closingPreview = true
            return
        }
        event.accepted = false
        closePreview()
    }
    NumberAnimation {
        id: motion; target: win; property: "timeMs"; from: 0; to: 220; duration: 220
        onFinished: win.travelling = false
    }
    NumberAnimation { id: intro; target: win; property: "panelProgress"; to: 1; duration: 235; easing.type: Easing.OutCubic }
    NumberAnimation {
        id: outro; target: win; property: "panelProgress"; to: 0; duration: 105; easing.type: Easing.InQuad
        onFinished: win.close()
    }
    NumberAnimation { id: reveal; target: win; property: "resultsProgress"; to: 1; duration: 145; easing.type: Easing.OutCubic }
    Timer { id: acknowledge; interval: 2800; onTriggered: win.mockTitle = "" }
    Shortcut {
        sequence: "Escape"
        onActivated: {
            if (grid.activeFocus) search.forceActiveFocus(Qt.BacktabFocusReason)
            else if (search.text.length) { search.text = ""; search.forceActiveFocus() }
            else win.closePreview()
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
        readonly property real pad: 40
        property real tileWidth: grid.cellWidth-8
        property real tileHeight: 67
        property var tail: win.wake
        readonly property real roomLeft: Math.max(0, win.carrierPosition.x-grid.contentX)
        readonly property real roomRight: Math.max(0, grid.contentX+grid.width-win.carrierPosition.x-tileWidth)
        readonly property real roomTop: Math.max(0, win.carrierPosition.y-grid.contentY)
        readonly property real roomBottom: Math.max(0, grid.contentY+grid.height-win.carrierPosition.y-tileHeight)
        readonly property real roomScale: Math.min(1,
            tail[0] === 0 ? 1 : (tail[0] < 0 ? roomLeft : roomRight)/Math.abs(tail[0]),
            tail[1] === 0 ? 1 : (tail[1] < 0 ? roomTop : roomBottom)/Math.abs(tail[1]))
        onTailChanged: requestPaint()
        onRoomScaleChanged: requestPaint()
        // A quiet outline follows the wake. Restore the dark focus stroke
        // after the deformation drains so a dark seam never crosses a label.
        property real contourStrength: !win.travelling ? 1 :
           win.travelProgress < .985 ? 0 : (win.travelProgress-.985)/.015
        onContourStrengthChanged: requestPaint()
        onTileWidthChanged: requestPaint()
        onTileHeightChanged: requestPaint()
        onCornersChanged: requestPaint()
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onPaint: {
            const c=getContext("2d"); c.reset(); c.clearRect(0,0,width,height)
            c.translate(pad+1.5,pad+1.5)
            Drop.path(c,tileWidth-3,tileHeight-3,corners,tail[0]*roomScale,tail[1]*roomScale)
            c.fillStyle=win.accent; c.fill()
            if (contourStrength < 1) {
                c.globalAlpha=.48*(1-contourStrength)
                c.strokeStyle="#52723b"; c.lineWidth=1.65; c.stroke()
            }
            if (contourStrength > .01) {
                c.globalAlpha=contourStrength
                c.strokeStyle=win.accentInk; c.lineWidth=2; c.stroke()
            }
        }
    }

    Rectangle {
        anchors.fill: parent; radius: 32; color: win.surface
        border.color: win.line; border.width: 1
        Item {
            id: panelContents
            anchors.fill: parent
            scale: .973 + .027*win.panelProgress
            opacity: .84 + .16*win.panelProgress
            transform: Translate { y: win.panelOffset() }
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
            onClicked: win.closePreview()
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
            opacity: .84 + .16*win.resultsProgress
            transform: Translate { y: 7*(1-win.resultsProgress) }
            property int hovered: -1
            model: catalog.results
            currentIndex: win.selected
            activeFocusOnTab: true
            keyNavigationEnabled: false
            onActiveFocusChanged: if (!activeFocus) win.stopCarrier()

            // Paint below all labels. There is only one accent shape at a time,
            // including while it crosses the gap; it is never a pointer target.
            Item {
                parent: grid.contentItem
                z: 0
                Repeater {
                    model: win.resultCount
                    delegate: Rectangle {
                        required property int index
                        readonly property point cell: win.tilePoint(index)
                        x: cell.x; y: cell.y
                        width: grid.cellWidth-8; height: 67; radius: 19
                        color: grid.hovered === index && !catalog.pending ? win.line : win.layer
                    }
                }
            }
            FocusForm {
                parent: grid.contentItem
                z: 1
                visible: grid.activeFocus && win.resultCount > 0
                width: tileWidth+2*pad; height: tileHeight+2*pad
                x: win.carrierPosition.x-pad; y: win.carrierPosition.y-pad
                Accessible.ignored: true
            }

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
                width: grid.cellWidth-8; height: 67; z: 2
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
                    id: badge
                    x: 15; width: 39; height: 39; radius: 14
                    anchors.verticalCenter: parent.verticalCenter
                    color: tile.focused ? win.surface : win.badgeColors[tile.index%win.badgeColors.length]
                    // The badge marks the destination immediately; unlike the
                    // accent carrier it never moves and never covers a label.
                    border.width: tile.focused && win.travelling ? 1.5 : 0
                    border.color: win.accentInk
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
                    onEntered: grid.hovered = tile.index
                    onExited: if (grid.hovered === tile.index) grid.hovered = -1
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
}
