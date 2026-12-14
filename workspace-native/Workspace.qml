import QtQuick
import QtQuick.Controls
import QtQuick.Shapes
import QtQuick.Window

Window {
    id: win
    objectName: "formaPanel"
    title: "Forma 3 · Стык"
    flags: Qt.FramelessWindowHint | Qt.X11BypassWindowManagerHint | Qt.WindowStaysOnTopHint
    visible: false
    color: "transparent"
    // Keep the compositor's backing window fixed while the painted geometry changes.
    x: dockMode ? dockScreen.x : Screen.virtualX + 24
    y: dockMode ? dockScreen.y : Screen.virtualY + 54
    width: dockMode ? dockScreen.width : Math.min(720, Screen.width - 44)
    height: dockMode ? Math.min(772, dockScreen.height) : Math.min(644, Screen.height - 64)

    readonly property bool anchored: bridge.anchorMode
    readonly property bool dockMode: bridge.barMode
    readonly property bool hasSource: !!opener || (dockMode && dockView !== "")
    property point dockPoint: Qt.point(0, 0)
    property rect dockScreen: Qt.rect(Screen.virtualX, Screen.virtualY, Screen.width, Screen.height)
    property Item materialAnchor: null
    property point materialOrigin: Qt.point(0, 0)
    property size materialSize: Qt.size(0,0)
    readonly property rect materialRect: materialAnchor
        ? Qt.rect(materialOrigin.x - x, materialOrigin.y - y, materialSize.width, materialSize.height)
        : Qt.rect(0, 0, 0, 0)
    readonly property bool materialActive: materialAnchor !== null && progress > 0
    property string dockView: ""
    property bool reduced: bridge.reduceMotion || desktop.reduced
    property bool dark: dockMode && desktop.palette.mode ? desktop.palette.mode === "dark" : desktop.dark
    readonly property bool paletteMatchesMode: !desktop.palette.mode || desktop.palette.mode === (dark ? "dark" : "light")
    function tone(role, darkFallback, lightFallback) {
        return paletteMatchesMode && desktop.palette[role] ? desktop.palette[role] : dark ? darkFallback : lightFallback
    }
    readonly property color accent: ({leaf: "#d2f3ab", iris: "#ded0ff", clay: "#ffd6ba"})[desktop.tone]
        || tone("primary_container", "#514064", "#e7d8ff")
    readonly property color ink: tone("on_surface", "#f0e9f1", "#211e24")
    readonly property color accentInk: ({leaf: "#213410", iris: "#2c214a", clay: "#392615"})[desktop.tone]
        || tone("on_primary_container", "#f4e3ff", "#302335")
    readonly property color paper: tone("surface_container", "#211e25", "#f5f0f7")
    readonly property color tray: tone("surface_container_high", "#2c2831", "#ece6ef")
    readonly property color edge: tone("outline_variant", "#514b57", "#d0c6d3")
    readonly property color muted: tone("on_surface_variant", "#cec4d1", "#514956")
    readonly property color seam: tone("outline", "#ac9eb1", "#776b7c")
    // Custom containers are pastel. Use their dark partner for fine marks on light paper.
    readonly property bool customTone: ["leaf", "iris", "clay"].includes(desktop.tone)
    readonly property color brandFill: customTone ? (dark ? accent : accentInk)
        : tone("primary", "#dec1f8", "#674c7c")
    readonly property color brandInk: customTone ? (dark ? accentInk : accent)
        : tone("on_primary", "#332148", "#ffffff")
    readonly property color cool: tone("tertiary_container", "#204e54", "#b9eee5")
    readonly property color coolInk: tone("on_tertiary_container", "#b9eee5", "#103834")
    readonly property color blush: tone("secondary_container", "#584054", "#f7d8de")
    readonly property color blushInk: tone("on_secondary_container", "#ffdae7", "#3b1a2a")
    readonly property color tileBase: tone("surface_container_lowest", "#151216", "#ffffff")
    // Advance the shoulders first. All paths (including a departing surface)
    // evaluate this same function of the live position, even on a reversal.
    function spread(t) { return 1 - Math.pow(1 - t, 2.25) }
    readonly property real spanPhase: materialAnchor ? spread(progress) : progress
    readonly property real dropPhase: materialAnchor ? progress * (.72 + .28 * progress) : progress
    readonly property int inset: 20
    readonly property int contentInset: dockMode ? 18 : 22
    readonly property int contentTop: dockMode ? 82 : 96
    readonly property bool flushLauncher: dockMode && ["shelf","overview"].includes(materialAnchor?.materialRole)
    readonly property bool flushPower: dockMode && materialAnchor?.materialRole === "power"
    readonly property real panelX: flushPower ? pixel(materialRect.x + materialRect.width - panelW)
        : dockMode ? pixel(clamp(flushLauncher ? materialRect.x :
        page === "calendar" ? sourceX - panelW / 2 : sourceX - panelW * .24,
        flushLauncher ? 0 : inset, width - inset - panelW)) : inset
    readonly property real panelY: dockMode ? 69 : 72
    readonly property real desiredWidth: Math.min(width - inset * 2,
        ({workspaces: 550, overview: 588, controls: 530, shelf: 512, quickSettings: 500, layouts: 496, calendar: 380, network: 365, sound: 365, notifications: 390, power: powerChoice ? 378 : 396})[page] || 500)
    // At rest each route pays only for the content it exposes. Overflow belongs to its viewport.
    readonly property real footerHeight: footerText ? 34 : 18
    readonly property string footerText: page === "workspaces" || page === "overview"
        ? (bridge.notifyLabel || (bridge.available ? "" : "Переподключение  ·  F5"))
        : page === "layouts" ? layoutController.feedback : desktop.feedback
    readonly property int resultRowHeight: 42
    readonly property int resultSpacing: 5
    readonly property real shelfContentHeight: 56 + (desktop.pending || !desktop.results.length ? 28
        : Math.min(5 * (resultRowHeight + resultSpacing) - resultSpacing,
            desktop.results.length * (resultRowHeight + resultSpacing) - resultSpacing + (expandedApp ? 76 : 0)))
    readonly property real bodyHeight: ({
        workspaces: workspaceContent.implicitHeight, overview: workspaceContent.implicitHeight,
        shelf: shelfContentHeight, quickSettings: settingsContent.implicitHeight, controls: centerContent.implicitHeight,
        layouts: layoutsContent.implicitHeight, calendar: dateContent.implicitHeight,
        network: statusContent.implicitHeight, sound: statusContent.implicitHeight, notifications: statusContent.implicitHeight, power: (powerChoice ? powerPage.confirmHeight : powerOptions.implicitHeight)
    })[page] || 0
    property real panelW: dockMode ? desiredWidth : width - inset * 2
    property real panelH: dockMode ? Math.min(height - panelY - inset,
        Math.ceil((contentTop + bodyHeight + footerHeight) * Screen.devicePixelRatio) / Screen.devicePixelRatio)
        : height - panelY - 24
    Behavior on panelW { enabled: win.dockMode && win.progress > 0 && !win.reduced; NumberAnimation { duration: 245; easing.type: Easing.OutQuart } }
    Behavior on panelH { enabled: win.dockMode && win.progress > 0 && !win.reduced; NumberAnimation { duration: 245; easing.type: Easing.OutQuart } }
    readonly property real anchorWidth: Math.max(66, Math.min(130,
        (width - 44 - (activeChip.visible ? activeChip.width + 6 : 0) - 6 * (anchorsModel.count - 1)) / Math.max(1, anchorsModel.count)))
    readonly property bool compactHeight: panelH < 360
    readonly property var activeClient: bridge.windowRows.find(item => item.id === bridge.activeWindowId)
    property real progress: 0
    property real submittedOpenProgress: 0
    property bool requested: false
    property bool prepared: false
    property bool composited: true
    property bool animateMarker: false
    property bool shuttingDown: false
    property string page: "workspaces"
    property string powerChoice: ""
    readonly property bool statusPage: ["network","sound","notifications"].includes(page)
    readonly property var liveAudio: barState.data.audio || ({})
    readonly property var liveNetwork: barState.data.network || ({})
    readonly property var liveNotifications: barState.data.notifications || ({})
    property date today: new Date()
    property date monthCursor: new Date()
    readonly property bool thisMonth: monthCursor.getFullYear() === today.getFullYear()
        && monthCursor.getMonth() === today.getMonth()
    Connections {
        target: barState
        function onClockChanged() {
            if (win.page !== "calendar" || !win.requested) return
            const now = new Date()
            if (now.toDateString() !== win.today.toDateString()) win.today = now
        }
    }
    Spring { id: dayScene; k: 260; damping: 24; rate: 1.6 }
    property bool dayMode: false
    function calendarMode(next, snap) {
        dayMode = next
        if (snap || reduced) {
            dayScene.snap(next ? 1 : 0)
            calendarTabs.place(true)
        } else dayScene.target = next ? 1 : 0
    }
    function setMonth(next) {
        const d = (next.getFullYear() - monthCursor.getFullYear()) * 12 + next.getMonth() - monthCursor.getMonth()
        if (!d) return
        monthCursor = next
        // The heading and each week follow the same signed displacement.
        // A second click redirects the running spring without resetting any row.
        if (!reduced) calendarMotion.speed = clamp(calendarMotion.speed + Math.sign(d) * 550, -600, 600)
    }
    function advanceMonth(delta) {
        setMonth(new Date(monthCursor.getFullYear(), monthCursor.getMonth() + delta, 1))
    }
    Spring { id: calendarMotion; k: 280; damping: 20; rate: 1.08; tolerance: .035 }
    // The title blooms on every real reveal. No timer runs after it settles.
    Spring { id: flower; k: 270; damping: 19; rate: 1.45; tolerance: .008 }
    onRequestedChanged: flower.target = requested ? 1 : 0
    property int controlTab: 0
    Spring { id: pages; k: 246; damping: 22; tolerance: .006 }
    onControlTabChanged: {
        if (requested && interactive) pages.target = controlTab
        else pages.snap(controlTab)
    }
    property bool fullCenter: false
    readonly property bool inCenter: page === "controls" && fullCenter
    readonly property int activeCenterTab: requested && inCenter ? controlTab : -1
    readonly property var switches: barState.data.toggles || ({})
    readonly property var player: barState.data.media || ({})
    readonly property var systemStats: barState.data.sys || ({})
    readonly property var historyRows: barState.data["notif-history"] || []
    onActiveCenterTabChanged: {
        if (activeCenterTab >= 0 || !inCenter || progress === 0) barState.pollCenter(activeCenterTab)
        if (activeCenterTab >= 0) centerViewport.contentY = 0
    }
    Timer {
        interval: win.activeCenterTab === 1 ? 1000 : 2700
        repeat: true; running: win.activeCenterTab >= 0
        onTriggered: barState.pollCenter(win.activeCenterTab)
    }
    Timer { id: refreshCenter; interval: 350; onTriggered: if (win.activeCenterTab >= 0) barState.pollCenter(win.activeCenterTab) }
    function centerAction(name, close = false) {
        if (barState.action(name)) {
            if (close) closePanel(true)
            else refreshCenter.restart()
        }
    }
    function presentCenter(full) {
        fullCenter = full
        if (full) barState.closeLegacyPopup()
        expandCenter(false)
        centerViewport.contentY = 0
    }
    component CenterTools: Row {
        id: tools
        spacing: 3
        Repeater {
            model: [["capture","Снимок области"],["system","Параметры"],["lock","Заблокировать"],["power","Питание"]]
            FormButton {
                required property var modelData
                glyph: modelData[0]; Accessible.name: modelData[1]
                width: (tools.width - 9) / 4; height: tools.height
                selected: glyph === "power"
                ToolTip.visible: hovered || visualFocus
                ToolTip.text: modelData[1]
                onClicked: {
                    if (glyph === "capture") {
                        win.closePanel(true)
                        captureAfterExit.start()
                    } else win.centerAction(glyph,true)
                }
            }
        }
    }
    Timer {
        id: captureAfterExit; interval: 32; repeat: true
        onTriggered: {
            if (win.requested) stop()
            else if (win.progress === 0) { stop(); barState.action("capture") }
        }
    }
    property bool detailed: false
    readonly property bool compactControls: !fullCenter && !detailed && controlTab === 0
    readonly property bool connected: ["wifi", "ethernet"].includes(liveNetwork.type) || !!liveNetwork.vpn
    readonly property string notificationCount: "В истории " + (liveNotifications.historyLength || 0)
        + "  ·  В очереди " + (liveNotifications.waitingLength || 0)
    function expandCenter(full) {
        detailed = full
        controlTab = 0
        centerTabs.place(true)
        centerTabs.focusCurrent()
    }
    component Spring: FormaSpring { instant: win.reduced }
    // Stable buttons and type. Only the two physical edges change speed on reversal.
    component ChoiceRail: Item {
        id: rail
        required property var labels
        required property int current
        property bool tabs: true
        signal picked(int index)
        readonly property int size: width < 400 && labels.length > 2 ? 12 : 13
        readonly property bool compact: width < 432 && labels.length > 2
        readonly property var edges: {
            const n = labels.length
            const spans = labels.map(label => compact ? Math.ceil(metrics.advanceWidth(label)) + 10 : 0)
            const extra = (width - spans.reduce((sum, value) => sum + value, 0)) / n
            const a = [0]
            let x = 0
            for (let i = 0; i < n; ++i) {
                x += spans[i] + extra
                a.push(win.pixel(x))
            }
            return a
        }
        FontMetrics { id: metrics; font.pixelSize: rail.size; font.weight: Font.DemiBold }
        Spring { id: leading; tolerance: .22; rate: 1.16 }
        Spring { id: trailing; tolerance: .22; rate: 1.16 }
        function place(snap) {
            if (!labels || !edges || !width) return
            const a = edges[current], b = edges[current + 1]
            if (snap || win.reduced || !visible || !win.interactive) {
                leading.snap(a)
                trailing.snap(b)
                return
            }
            const right = a + b > leading.value + trailing.value
            leading.k = right ? 170 : 620
            leading.damping = right ? 19 : 40
            trailing.k = right ? 620 : 170
            trailing.damping = right ? 40 : 19
            leading.target = a
            trailing.target = b
        }
        function focusCurrent() {
            choices.itemAt(current)?.forceActiveFocus(Qt.TabFocusReason)
        }
        function choose(index) {
            picked((index + labels.length) % labels.length)
            focusCurrent()
        }
        Component.onCompleted: place(true)
        onEdgesChanged: place(true)
        onCurrentChanged: place(false)
        Rectangle { anchors.fill: parent; radius: height / 2; color: win.tray }
        Rectangle {
            id: mark
            x: win.pixel(win.clamp(leading.value, 0, rail.width)) + 2
            width: Math.max(0, win.pixel(Math.min(rail.width, trailing.value)) - x - 2)
            y: 2; height: rail.height - 4
            radius: Math.min(height / 2, width / 2)
            color: win.brandFill
        }
        Repeater {
            id: choices
            model: rail.labels
            Button {
                id: segment
                required property int index
                required property string modelData
                readonly property bool chosen: rail.current === index
                x: rail.edges[index]; width: rail.edges[index+1] - x; height: rail.height
                padding: 2; hoverEnabled: true
                Accessible.name: modelData
                Accessible.role: rail.tabs ? Accessible.PageTab : Accessible.RadioButton
                Accessible.selected: chosen
                Accessible.checked: chosen
                focusPolicy: chosen || activeFocus ? Qt.StrongFocus : Qt.ClickFocus
                onClicked: rail.picked(index)
                Keys.onLeftPressed: rail.choose(index - 1)
                Keys.onRightPressed: rail.choose(index + 1)
                Keys.onPressed: event => {
                    if (event.key !== Qt.Key_Home && event.key !== Qt.Key_End) return
                    rail.choose(event.key === Qt.Key_Home ? 0 : rail.labels.length - 1)
                    event.accepted = true
                }
                Keys.onReturnPressed: rail.choose(index)
                contentItem: Item {
                    Label {
                        id: baseText
                        anchors.fill: parent
                        text: segment.modelData
                        font.pixelSize: rail.size
                        font.weight: Font.DemiBold
                        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                        color: win.ink
                    }
                    // Paint the inverse ink only where the elastic marker passes.
                    Item {
                        clip: true
                        x: Math.max(0, mark.x - segment.x - segment.leftPadding)
                        width: Math.max(0, Math.min(parent.width, mark.x+mark.width-segment.x-segment.leftPadding) - x)
                        height: parent.height
                        Label {
                            x: -parent.x; width: baseText.width; height: baseText.height
                            font: baseText.font; text: baseText.text; color: win.brandInk
                            horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                        }
                    }
                }
                background: Rectangle {
                    color: Qt.alpha(win.ink, segment.down ? .12 : segment.hovered ? .055 : 0)
                    border.width: segment.visualFocus ? 2 : 0
                    border.color: win.ink
                    radius: height/2
                }
            }
        }
    }
    component VolumeControl: Slider {
        id: volume
        property bool interfaceLevel: false
        property bool microphone: false
        readonly property var level: interfaceLevel ? desktop.volume : microphone ? win.liveAudio.mic : win.liveAudio.vol
        objectName: interfaceLevel ? "interfaceVolume" : microphone ? "inputVolume" : "systemVolume"
        focusPolicy: Qt.StrongFocus
        from: 0; to: 100; stepSize: 1
        padding: 8
        live: true
        readonly property bool levelAvailable: level !== undefined
        enabled: levelAvailable
        Accessible.name: interfaceLevel ? "Громкость звука Forma" : microphone ? "Уровень микрофона" : "Громкость системы"
        Accessible.description: Math.round(value) + "%"
        readonly property bool showReading: !win.reduced && (pressed || lift.value > .55)
        readonly property real knobY: height - 31
        readonly property real knobX: win.pixel(leftPadding + 11 + visualPosition * Math.max(0, availableWidth - 22))
        property real latest: -1
        Keys.onPressed: event => {
            if (event.key !== Qt.Key_Home && event.key !== Qt.Key_End) return
            event.accepted = true
            value = event.key === Qt.Key_Home ? from : to
            latest = value
            send()
        }
        property int committed: -1
        property int previous: -1
        property bool changedDuringDrag: false
        function confirmed() {
            if (previous < 0 || previous === level) return
            if (pressed) {
                changedDuringDrag = true
                if (Math.floor(previous / 10) !== Math.floor(level / 10)) desktop.playLevel(true, interfaceLevel ? 2 : microphone ? 1 : 0)
            } else {
                changedDuringDrag = false
                desktop.playLevel(false, interfaceLevel ? 2 : microphone ? 1 : 0)
            }
        }
        property real lastVisual: 0
        Binding {
            target: volume
            property: "value"
            when: !volume.pressed && volume.committed < 0
            value: volume.level ?? 0
            restoreMode: Binding.RestoreNone
        }
        Timer {
            id: flushVolume; interval: 46
            onTriggered: volume.send()
        }
        Timer {
            id: feedbackTimeout; interval: 680
            onTriggered: volume.committed = -1
        }
        function send() {
            if (latest < 0) return
            previous = level
            if (interfaceLevel) {
                desktop.setting("volume", latest)
                confirmed()
                latest = -1
                return
            }
            committed = latest
            barState.volume(latest, microphone)
            latest = -1
            feedbackTimeout.restart()
        }
        Connections {
            target: barState
            function onChanged() {
                if (volume.latest < 0 && volume.committed >= 0 && volume.level === volume.committed) {
                    volume.confirmed()
                    feedbackTimeout.stop()
                    volume.committed = -1
                }
            }
        }
        Spring { id: lift; k: 420; damping: 22; rate: 1.0; tolerance: .005 }
        Spring { id: stretch; k: 300; damping: 14; rate: 1.45; tolerance: .006 }
        onPressedChanged: {
            lift.target = pressed ? 1 : 0
            if (pressed) lastVisual = visualPosition
            else {
                flushVolume.stop()
                send()
                if (changedDuringDrag && committed < 0) desktop.playLevel(false, interfaceLevel ? 2 : microphone ? 1 : 0)
                changedDuringDrag = false
                stretch.target = 0
            }
        }
        onMoved: {
            latest = Math.round(value)
            if (pressed && !win.reduced) {
                stretch.snap(win.clamp((visualPosition - lastVisual) * 9, -.22, .22))
                stretch.target = 0
                lastVisual = visualPosition
            }
            if (!flushVolume.running) flushVolume.start()
        }
        background: Item {
            anchors.fill: parent
            Rectangle {
                x: volume.leftPadding; y: volume.knobY - 7
                width: volume.availableWidth; height: 14; radius: 7; color: win.tray
                border.width: volume.activeFocus ? 1 : 0; border.color: win.brandFill
                Rectangle {
                    width: volume.value === 0 ? 0 : Math.max(0, volume.knobX - parent.x - 7); height: parent.height
                    radius: 7; topRightRadius: 2; bottomRightRadius: 2; color: win.brandFill
                    Item {
                        anchors.fill: parent
                        visible: parent.width > 18
                        Repeater {
                            model: Math.max(0, Math.floor((parent.width - 8) / 6))
                            Rectangle {
                                required property int index
                                readonly property real d: parent.width - x
                                readonly property real amp: volume.interfaceLevel ? .6 : 1
                                readonly property real ripple: Math.sin(d / 5 + lift.value * 7 + stretch.value * 13)
                                x: 6 + index * 6
                                width: 3; radius: 1.5
                                height: 2 + amp * (1 + ripple) * (1.3 + Math.max(0,lift.value) * 3)
                                anchors.verticalCenter: parent.verticalCenter
                                color: win.brandInk
                            }
                        }
                    }
                }
            }
            Repeater {
                model: 21
                Rectangle {
                    required property int index
                    readonly property bool major: index % 5 === 0
                    readonly property bool passed: volume.value > 0 && index * 5 <= volume.value
                    x: win.pixel(volume.leftPadding + 11 + (volume.availableWidth - 22) * index / 20 - width / 2)
                    y: volume.knobY + 16
                    width: major ? 2 : 1
                    height: (major ? 8 : 4) + (passed ? 2 : 0)
                    radius: .5
                    color: passed ? win.brandFill : win.seam
                    Behavior on height { enabled: !win.reduced; NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }
                }
            }
        }
        handle: Item {
            x: volume.knobX - 11; y: volume.knobY - 11; width: 22; height: 22
            readonly property real raised: win.clamp(lift.value, 0, 1)
            Rectangle {
                x: 8; width: 6; radius: 3
                y: -win.pixel(4 * parent.raised); height: win.pixel(4 * parent.raised) + 6
                color: win.brandFill; visible: !win.reduced && parent.raised > .01
            }
            Rectangle {
                anchors.centerIn: parent
                width: 8 + win.pixel(24 * Math.abs(stretch.value))
                height: 26 - win.pixel(8 * Math.abs(stretch.value))
                radius: 4; color: win.brandFill
                border.width: volume.activeFocus ? 2 : 0; border.color: win.brandInk
            }
            Rectangle {
                height: 22; width: 46; radius: 11; bottomRightRadius: 4
                rotation: stretch.value * 42
                x: Math.max(-volume.handle.x, Math.min(-12, volume.width - volume.handle.x - width))
                // A separate line keeps both the label and the raised reading clear at 0%.
                y: -10 - win.pixel(lift.value * 12)
                visible: volume.showReading
                color: win.brandFill
                Label {
                    anchors.centerIn: parent; text: Math.round(volume.value) + "%"
                    color: win.brandInk; font.pixelSize: 12; font.weight: Font.DemiBold
                }
            }
        }
        Label {
            x: volume.leftPadding; y: 1
            text: !volume.levelAvailable ? "Громкость недоступна" : (volume.interfaceLevel ? "Звуки Forma" : volume.microphone ? "Микрофон" : win.liveAudio.muted ? "Без звука" : "Громкость")
                + (volume.showReading ? "" : " · " + Math.round(volume.value) + "%")
            color: win.ink; font.weight: Font.DemiBold
        }
    }
    property bool powerAccepted: false
    property bool settingsFromCenter: false
    property string powerReturn: ""
    property Item quickOrigin: null
    property Item powerOrigin: null
    property real powerProgress: 0
    readonly property string clockValue: desktop.clockTime
    property Item opener: null
    readonly property bool interactive: requested && progress >= (dockMode && materialAnchor ? .987 : .999)
    readonly property bool searchAcceptsInput: requested && page === "shelf"
    readonly property real sourceX: dockMode && hasSource ? dockPoint.x - x :
        opener ? anchorBar.x + opener.x + opener.width / 2 : dockMode ? width * .35 : panelX + 50
    readonly property real sourceY: dockMode && hasSource ? dockPoint.y - y :
        opener ? anchorBar.y + opener.y + opener.height - 4 : panelY + 1
    readonly property real shapeX: mix(materialAnchor ? materialRect.x + materialAnchor.materialRadius : sourceX - 20, panelX, spanPhase)
    readonly property real shapeY: mix(materialAnchor ? materialRect.y + materialRect.height : sourceY, panelY, progress)
    readonly property real shapeW: mix(materialAnchor ? materialRect.width - 2 * materialAnchor.materialRadius : 40, panelW, spanPhase)
    readonly property real shapeH: mix(materialAnchor ? 0 : 11, panelH, dropPhase)
    readonly property bool openingContent: dockMode && progress > 0 && !interactive
    readonly property bool showHeading: !dockMode || (shapeH >= 76
        && shapeW >= Math.min(panelW - 1, heading.implicitWidth + contentInset * 2))
    readonly property rect openingCloseRegion: {
        if (!requested || interactive || !closeButton.visible) return Qt.rect(0, 0, 0, 0)
        const left = Math.floor(closeButton.x), top = Math.floor(closeButton.y)
        return Qt.rect(left, top, Math.ceil(closeButton.x + closeButton.width) - left,
                                 Math.ceil(closeButton.y + closeButton.height) - top)
    }
    readonly property real bodyViewport: Math.max(0, panel.height - contentTop - footerHeight)

    function mix(a, b, t) { return a + (b - a) * t }
    function clamp(value, lower, upper) { return Math.max(lower, Math.min(upper, value)) }
    function pixel(a) { return Math.round(a * Screen.devicePixelRatio) / Screen.devicePixelRatio }
    function revealBody(firstHeight) {
        return showHeading && (!openingContent || (shapeW >= Math.min(265, panelW - 1) && bodyViewport >= firstHeight))
    }
    function keepFocusVisible(item) {
        if (!interactive || !item) return
        for (let ancestor = item.parent; ancestor; ancestor = ancestor.parent) {
            if (!(ancestor instanceof Flickable)) continue
            const viewport = ancestor
            const point = item.mapToItem(viewport.contentItem, 0, 0)
            const top = viewport.contentY
            const bottom = top + viewport.height
            const next = point.y < top ? point.y : point.y + item.height > bottom
                ? point.y + item.height - viewport.height : top
            if (next !== top)
                viewport.contentY = clamp(next, viewport.originY, viewport.originY + Math.max(0, viewport.contentHeight - viewport.height))
            return
        }
    }
    function has(name) { return bridge.componentEnabled(name) }
    function primaryPage() {
        return ["workspaces", "overview", "shelf", "quickSettings", "layouts", "power"].find(has) || "workspaces"
    }
    function changePage(view, restoreCenter = false) {
        page = view
        desktop.clearFeedback()
        if (view === "shelf") {
            appIndex = 0
            enteredQuery = -1
            desktop.search(searchInput.text)
        }
        if (view === "layouts") layoutController.inspect()
        if (view === "quickSettings") desktop.readWifi()
        if (view === "calendar") { today = new Date(); monthCursor = today; calendarMotion.snap(0); calendarMode(false, true) }
        if (view === "controls") {
            barState.refreshToggles()
            if (!restoreCenter) { fullCenter = false; detailed = false; controlTab = 0 }
            centerTabs.place(true)
        }
        if (view === "power") {
            powerMotion.stop()
            powerProgress = 0
            powerOrigin = null
            powerChoice = ""
            powerAccepted = false
        }
        if (restoreCenter) {
            Qt.callLater(() => {
                if (requested && page === "controls" && controlTab === 2)
                    centerSettings.forceActiveFocus(Qt.TabFocusReason)
            })
        } else Qt.callLater(focusInitial)
    }
    function back() {
        if (page === "quickSettings" && settingsFromCenter) {
            settingsFromCenter = false
            changePage("controls", true)
            return
        }
        if (page === "power" && powerChoice && !powerAccepted) {
            const origin = powerOrigin
            powerChoice = ""
            animatePower(0)
            desktop.clearFeedback()
            Qt.callLater(() => {
                if (requested && page === "power" && !powerChoice && origin === powerOrigin)
                    (origin || powerFirst).forceActiveFocus(Qt.TabFocusReason)
            })
            return
        }
        if ((page === "layouts" || page === "power") && powerReturn) {
            if (page === "layouts") layoutController.cancel()
            const previous = powerReturn
            powerReturn = ""
            changePage(previous)
            if (["quickSettings","controls"].includes(previous) && quickOrigin) {
                Qt.callLater(() => quickOrigin.forceActiveFocus(Qt.TabFocusReason))
            }
            return
        }
        closePanel(true)
    }
    function updateInput() {
        if (!prepared) return
        const regions = []
        if (anchored && !dockMode) regions.push(Qt.rect(22, 14, Math.min(width - 44, anchorBar.width), 40))
        if (interactive) regions.push(Qt.rect(panelX, panelY, panelW, Math.min(panelH,shapeH)))
        else if (openingCloseRegion.width > 0) regions.push(openingCloseRegion)
        bridge.setOverlayInputRegions(win, regions)
        updatePaint()
    }
    property string dockPaintMode: ""
    readonly property bool dockPaintNeeded: requested || progress > 0 || departures.children.length > 0
    onDockPaintNeededChanged: updatePaint()
    function updatePaint() {
        if (!prepared) return
        if (dockMode && !dockPaintNeeded) {
            // A redirected transparent backing pixmap can turn opaque when
            // X11 changes compositing state. At rest it must cover no pixels.
            if (dockPaintMode !== "empty" && bridge.setOverlayPaintRegion(win, []))
                dockPaintMode = "empty"
            return
        }
        if (composited) {
            if (dockMode) {
                const mode = width + "x" + height
                if (dockPaintMode !== mode && bridge.setOverlayPaintRegion(win, [Qt.rect(0, 0, width, height)]))
                    dockPaintMode = mode
            }
            return
        }
        dockPaintMode = ""
        const regions = []
        if (anchored && !dockMode) regions.push(Qt.rect(22, 14, Math.min(width - 44, anchorBar.width), 40))
        if (progress > .001) {
            const top = hasSource ? Math.min(shapeY, sourceY) : shapeY
            regions.push(Qt.rect(Math.floor(shapeX - 1), Math.floor(top), Math.ceil(shapeW + 2), Math.ceil(shapeH + shapeY - top + 1)))
        }
        bridge.setOverlayPaintRegion(win, regions)
    }
    function clearDepartures() {
        for (const skin of departures.children) skin.discard()
    }
    function openFromDock(view, screenX, screenY, screenBounds, source) {
        const sameScreen = screenBounds.x === dockScreen.x && screenBounds.y === dockScreen.y
        const different = dockView !== "" && (materialAnchor !== source || !sameScreen || (!source && dockView !== view))
        let resume = 0
        if (!sameScreen || reduced) clearDepartures()
        if (different) {
            motion.stop()
            if (!reduced && sameScreen && materialActive) {
                const shown = requested ? Math.min(progress, submittedOpenProgress) : progress
                if (shown > 0) departure.createObject(departures, {
                    route: dockView, source: materialAnchor, cap: materialRect,
                    caption: heading.caption, titleSize: heading.size, titleWidth: heading.implicitWidth,
                    body: Qt.rect(panelX, panelY, panelW, panelH), progress: shown
                })
            }
            // Do not release X focus between two buttons of the same panel.
            requested = false
            enteredQuery = -1
            if (page === "layouts") layoutController.cancel()
            bridge.cancelPendingAction()
            progress = 0
            updateInput()
        }
        if (progress === 0) {
            for (const skin of departures.children) {
                if (skin.visible && skin.source === source) {
                    if (skin.route === view) resume = skin.progress
                    skin.discard()
                }
            }
            dockScreen = screenBounds
            dockPoint = Qt.point(screenX, screenY)
            materialAnchor = source || null
            if (source) {
                materialOrigin = Qt.point(screenX - source.width / 2, screenY - source.height + 4)
                materialSize = Qt.size(source.width, source.height)
            }
        }
        dockView = view
        open(view, null, resume)
    }
    function showPage(view) {
        if (!has(view)) return
        if (requested && page === view && view === "controls" && !fullCenter) { presentCenter(true); return }
        if (requested && page === view) { if (view === "controls" || view === "overview") closePanel(true); return }
        if (dockMode) dockLoader.item?.openPage(view)
        else open(view, null)
        if (view === "controls" && requested) presentCenter(true)
    }
    function open(view, source, resume = 0) {
        if (requested && page === view) { closePanel(true); return }
        if (!composited && bridge.hasX11Compositor(win)) {
            composited = true
            if (dockMode) updatePaint()
            else bridge.setOverlayPaintRegion(win, [Qt.rect(0, 0, width, height)])
        }
        powerReturn = ""
        settingsFromCenter = false
        if (requested) {
            if (page === "layouts") layoutController.cancel()
            if (source) opener = source
            changePage(view)
            return
        }
        if (progress === 0 || !opener) opener = source
        if (progress === 0 || page !== view) changePage(view)
        if (dockMode && !reduced && progress === 0 && materialAnchor)
            progress = resume || Math.min(.12, 26 / Math.max(1, panelH))
        requested = true
        desktop.playPanel(true)
        bridge.acquireOverlayFocus(win)
        if (searchAcceptsInput) focusInitial()
        retarget(1)
    }
    function closePanel(restore) {
        if (!requested) return
        requested = false
        if (restore) desktop.playPanel(false)
        retarget(0)
        enteredQuery = -1
        if (page === "layouts") layoutController.cancel()
        bridge.cancelPendingAction()
        bridge.releaseOverlayFocus(win, restore)
    }
    function retarget(target) {
        const interruptingOpening = target === 0 && motion.running && motion.to === 1
            && dockMode
        motion.stop()
        if (interruptingOpening)
            progress = Math.min(progress, submittedOpenProgress)
        if (target === 1)
            submittedOpenProgress = progress
        if (reduced) {
            progress = target
            settled()
            return
        }
        motion.from = progress
        motion.to = target
        let distance = Math.abs(target - progress)
        motion.duration = Math.max(55, Math.round((target ? 325 : 195) * distance))
        // A reversal should recede visibly on its first new frame, even when
        // the compositor still has a frame from the opening in flight.
        motion.easing.type = target ? Easing.OutQuart : Easing.OutCubic
        motion.start()
    }
    function settled() {
        if (requested || progress > 0) return
        opener = null
        if (!anchored && !shuttingDown) {
            // A direct invocation can reverse this closing frame before quitting.
            Qt.callLater(() => { if (!requested && progress === 0) { shuttingDown = true; bridge.dismiss() } })
        }
    }
    function focusInitial() {
        if (searchAcceptsInput) { searchInput.forceActiveFocus(Qt.TabFocusReason); return }
        if (!interactive) return
        if (page === "workspaces" || page === "overview") {
            const index = bridge.workspaceRows.findIndex(ws => ws.name === bridge.activeWorkspace)
            const node = desks.itemAt(Math.max(index, 0))
            if (node) { node.forceActiveFocus(Qt.TabFocusReason); return }
        }
        if (page === "sound" && materialAnchor?.materialRole === "microphone")
            directAudio.focusMic()
        else if (win.statusPage) statusPrimary.forceActiveFocus(Qt.TabFocusReason)
        else if (page === "controls") centerTabs.focusCurrent()
        else if (page === "calendar") calendarTabs.focusCurrent()
        else if (page === "quickSettings") settingsFirst.forceActiveFocus(Qt.TabFocusReason)
        else if (page === "power") powerFirst.forceActiveFocus(Qt.TabFocusReason)
        else if (page === "layouts") {
            const choice = layoutsRepeater.itemAt(0)
            if (choice) choice.forceActiveFocus(Qt.TabFocusReason)
        } else closeButton.forceActiveFocus(Qt.TabFocusReason)
    }
    function focusDesk(index) {
        if (!desks.count) return
        const node = desks.itemAt((index + desks.count) % desks.count)
        if (node) node.forceActiveFocus(Qt.TabFocusReason)
    }
    function syncWorkspaceCards() {
        const rows = bridge.workspaceRows
        for (let index = 0; index < rows.length; index++) {
            const row = rows[index]
            let existing = index
            while (existing < workspaceCards.count && workspaceCards.get(existing).identity !== row.id) existing++
            if (existing === workspaceCards.count) {
                workspaceCards.insert(index, {identity: row.id, workspaceData: row})
            } else {
                if (existing !== index) workspaceCards.move(existing, index, 1)
                workspaceCards.setProperty(index, "workspaceData", row)
            }
        }
        if (workspaceCards.count > rows.length) workspaceCards.remove(rows.length, workspaceCards.count - rows.length)
    }
    function focusLayout(index, direction) {
        const count = layoutsRepeater.count
        for (let offset = 1; offset <= count; offset++) {
            const node = layoutsRepeater.itemAt((index + direction * offset + count) % count)
            if (node?.enabled) { node.forceActiveFocus(Qt.TabFocusReason); return }
        }
    }
    function placeMarker(animate) {
        if (page !== "workspaces" && page !== "overview") { marker.visible = false; return }
        const index = bridge.workspaceRows.findIndex(ws => ws.name === bridge.activeWorkspace)
        const box = desks.itemAt(index)
        if (!box || !box.visible || !interactive || !box.width) { marker.visible = false; return }
        const origin = grid.mapToItem(marker.parent, 0, 0)
        const row = Math.floor(index / grid.columns)
        const column = index % grid.columns
        animateMarker = animate && marker.visible && !reduced
        marker.x = origin.x + column * (box.width + grid.spacing) + box.width - 44
        marker.y = origin.y + row * (box.height + grid.spacing) + box.height - 16
        marker.width = 28
        marker.visible = true
    }
    property int appIndex: 0
    property int enteredQuery: -1
    property string expandedApp: ""
    function moveResult(offset) {
        if (desktop.pending || !desktop.results.length) return
        appIndex = Math.max(0, Math.min(desktop.results.length - 1, appIndex + offset))
        appList.positionViewAtIndex(appIndex, ListView.Contain)
    }
    function windowMatches(entry) {
        if (!entry || !bridge.available) return []
        const id = entry.id.replace(/\.desktop$/, "").toLowerCase()
        const startup = (entry.className || "").toLowerCase()
        const uniqueClass = startup && entry.uniqueClass
        return bridge.windowRows.filter(item => {
            const appId = (item.appId || "").toLowerCase()
            const appClass = (item.appClass || "").toLowerCase()
            const appInstance = (item.appInstance || "").toLowerCase()
            return appId ? appId === id : appClass === id || appInstance === id || (uniqueClass && (appClass === startup || appInstance === startup))
        })
    }
    function activateResult(index, launchNew) {
        if (desktop.pending) { enteredQuery = desktop.revision; return }
        const entry = desktop.results[index]
        if (!entry) return
        const windows = windowMatches(entry)
        if (!launchNew && windows.length === 1) bridge.activateWindow(windows[0].id)
        else if (!launchNew && windows.length > 1) {
            expandedApp = expandedApp === entry.id ? "" : entry.id
            Qt.callLater(() => appList.positionViewAtIndex(index, ListView.Contain))
        } else if (desktop.launch(entry.id, desktop.revision)) closePanel(true)
    }
    function powerTitle(action) {
        return ({suspend: "Сон", restart: "Перезагрузка", off: "Выключение", signout: "Выход из сеанса"})[action] || "Питание"
    }
    function choosePower(source) {
        if (powerOrigin !== source) {
            powerMotion.stop()
            powerProgress = 0
            powerOrigin = source
        }
        powerChoice = source.powerAction
        desktop.clearFeedback()
        animatePower(1)
    }
    function animatePower(to) {
        powerMotion.stop()
        const distance = Math.abs(to - powerProgress)
        if (reduced || distance === 0) { powerProgress = to; return }
        powerMotion.from = powerProgress
        powerMotion.to = to
        powerMotion.duration = Math.max(36, Math.round(183 * distance))
        powerMotion.start()
    }
    function outline(inset, drop) {
        const x = shapeX + inset, y = shapeY + inset + drop, w = shapeW - inset * 2, h = shapeH - inset * 2
        const r = Math.min(22 - inset, w / 4, h / 2)
        const c = clamp(sourceX, x + 7, x + w - 7)
        const tip = Math.min(y, sourceY + inset + drop)
        const neck = hasSource && tip < y ? Math.min(13, (w - r * 2) / 4) * Math.min(1, progress * 4) : 0
        const left = neck ? Math.min(neck, (c - x) * .55) : 0
        const right = neck ? Math.min(neck, (x + w - c) * .55) : 0
        const tl = neck ? Math.min(r, c - left - x) : r
        const tr = neck ? Math.min(r, x + w - c - right) : r
        let d = `M ${x + tl} ${y}`
        if (neck) {
            d += ` H ${c - left} C ${c - left*.47} ${y} ${c - left*.46} ${tip} ${c} ${tip}`
            d += ` C ${c + right*.46} ${tip} ${c + right*.47} ${y} ${c + right} ${y}`
        }
        return d + ` H ${x+w-tr} Q ${x+w} ${y} ${x+w} ${y+tr} V ${y+h-r}` +
            ` Q ${x+w} ${y+h} ${x+w-r} ${y+h} H ${x+r} Q ${x} ${y+h} ${x} ${y+h-r}` +
            ` V ${y+tl} Q ${x} ${y} ${x+tl} ${y} Z`
    }

    Component.onCompleted: {
        syncWorkspaceCards()
        bridge.prepareOverlay(win)
        composited = bridge.hasX11Compositor(win)
        if (dockMode && bridge.setOverlayPaintRegion(win, []))
            dockPaintMode = "empty"
        visible = true
    }
    Loader {
        id: dockLoader
        active: win.dockMode
        sourceComponent: FormaBar {
            accent: win.accent
            accentInk: win.accentInk
            night: win.tone("surface", "#1a171e", "#fcf7fd")
            panelPaper: win.paper
            cool: win.cool; coolInk: win.coolInk
            alternate: win.blush; alternateInk: win.blushInk
            surface: win.tray
            ink: win.ink
            quiet: win.muted
            edge: win.edge
            brand: win.brandFill
            brandInk: win.brandInk
            translucent: win.composited
            reduceMotion: win.reduced
            openView: win.requested ? win.page : ""
            materialEnabled: win.composited
            absorbedSource: win.materialActive ? win.materialAnchor.materialRole : ""
            onRequested: (view, screenX, screenY, screenBounds, source) => win.openFromDock(view, screenX, screenY, screenBounds, source)
            onLegacyRequested: {
                // Real Rofi and native/legacy external windows must not
                // cover a partly closing surface from another anchor.
                win.closePanel(true)
                win.clearDepartures()
                if (win.progress > 0) { motion.stop(); win.progress = 0; win.updateInput(); win.settled() }
            }
            onRejected: Qt.callLater(() => { console.error("Forma: верхняя кромка уже занята или недоступна."); Qt.exit(3) })
        }
        onLoaded: item.launch()
    }
    onFrameSwapped: {
        // Qt can advance the animation clock while a frame is still rendering.
        // Start an early close from the latest submitted opening position.
        if (requested && motion.running && motion.to === 1 && dockMode)
            submittedOpenProgress = progress
        if (prepared) return
        prepared = true
        Qt.callLater(() => {
            updateInput()
            if (initialPage && has(initialPage)) showPage(initialPage)
            else if (!anchored) open(primaryPage(), null)
        })
    }
    onProgressChanged: {
        if (interactive && dockMode) updateInput()
        else updatePaint()
        if (!requested && progress === 0 && fullCenter) barState.pollCenter(-1)
    }
    onOpeningCloseRegionChanged: updateInput()
    onInteractiveChanged: {
        updateInput()
        if (interactive) Qt.callLater(() => { focusInitial(); placeMarker(false) })
        else marker.visible = false
    }
    onWidthChanged: { updateInput(); Qt.callLater(() => placeMarker(false)) }
    onHeightChanged: updateInput()
    onPanelXChanged: updateInput()
    onPanelWChanged: updateInput()
    onPanelHChanged: updateInput()
    onActiveFocusItemChanged: if (activeFocusItem) Qt.callLater(keepFocusVisible, activeFocusItem)
    onReducedChanged: {
        if (reduced) clearDepartures()
        if (motion.running) retarget(requested ? 1 : 0)
        if (reduced) { centerTabs.place(true); calendarMode(dayMode, true); calendarMotion.snap(0) }
        if (reduced && powerMotion.running) animatePower(powerChoice ? 1 : 0)
    }
    onClosing: (event) => {
        if (!shuttingDown && requested) { event.accepted = false; closePanel(true) }
    }

    NumberAnimation { id: motion; target: win; property: "progress"; onFinished: win.settled() }
    NumberAnimation { id: powerMotion; target: win; property: "powerProgress"; easing.type: Easing.OutCubic }
    Connections {
        target: bridge
        function onChanged() {
            const emptyBefore = !workspaceCards.count
            win.syncWorkspaceCards()
            if (emptyBefore && workspaceCards.count && win.interactive && (win.page === "workspaces" || win.page === "overview"))
                Qt.callLater(win.focusInitial)
            Qt.callLater(() => win.placeMarker(true))
        }
        function onLaunchToggleRequested() {
            if (win.requested) win.closePanel(true)
            else if (win.dockMode) win.showPage(win.primaryPage())
            else win.open(win.opener ? win.page : win.primaryPage(), win.opener || (win.anchored ? firstAnchor() : null))
        }
        function onLaunchPageRequested(page) {
            if (page === "dismiss-controls") {
                if (win.page === "controls" && win.fullCenter) win.closePanel(true)
            } else if (page === "rofiKeyboard") dockLoader.item?.openLauncher(true)
            else win.showPage(page)
        }
        function onActionCommitted(kind, workspace, windowId) {
            if (kind === "workspace") {
                if (win.requested) {
                    bridge.acquireOverlayFocus(win)
                    Qt.callLater(win.focusInitial)
                }
            } else {
                win.closePanel(false)
            }
        }
    }
    Connections {
        target: desktop
        function onCatalogChanged() {
            if (!desktop.pending && win.page === "shelf" && win.requested && win.enteredQuery === desktop.revision) {
                win.enteredQuery = -1
                win.activateResult(0, false)
            }
        }
        function onPowerAccepted(action) {
            if (win.page === "power" && win.powerChoice === action && win.requested) {
                win.powerAccepted = true
                powerActions.focusFirst()
            }
        }
    }
    Connections {
        target: layoutController
        function onCommitted(mode) {
            Qt.callLater(() => {
                if (win.interactive && win.page === "layouts")
                    layoutActions.focusSecond()
            })
        }
    }
    Timer { interval: 3000; repeat: true; running: win.interactive && win.page === "quickSettings"; onTriggered: desktop.readWifi() }
    Shortcut {
        sequence: "Escape"
        enabled: win.requested
        onActivated: win.back()
    }
    function advanceOpeningTab(step) {
        if (page === "controls") controlTab = (controlTab + step + 4) % 4
        else calendarMode(step > 0, true)
    }
    readonly property bool openingTabs: requested && !interactive && (page === "controls" || page === "calendar")
    Shortcut { sequence: "Left"; enabled: win.openingTabs; onActivated: win.advanceOpeningTab(-1) }
    Shortcut { sequence: "Right"; enabled: win.openingTabs; onActivated: win.advanceOpeningTab(1) }
    Shortcut { sequence: "PgUp"; enabled: win.requested && win.page === "calendar" && !win.dayMode; onActivated: win.advanceMonth(-1) }
    Shortcut { sequence: "PgDown"; enabled: win.requested && win.page === "calendar" && !win.dayMode; onActivated: win.advanceMonth(1) }
    Shortcut { sequence: "F5"; enabled: win.interactive; onActivated: bridge.refresh() }
    Shortcut {
        sequence: "Alt+`"
        enabled: win.interactive && bridge.hasTrail
        onActivated: bridge.returnToTask()
    }
    ListModel { id: workspaceCards; dynamicRoles: true }

    component Glyph: FormaGlyph { tint: win.ink }

    component Label: Text {
        color: win.ink
        font.pixelSize: 13
        renderType: Text.QtRendering
        textFormat: Text.PlainText
    }
    // The short corner points into the next action. The icon never scales.
    component Petal: Rectangle {
        id: petal
        required property string sign
        property bool lit: false
        property bool pressed: false
        radius: width / 2
        bottomRightRadius: pressed ? width / 2 : lit ? 5 : 10
        Behavior on bottomRightRadius {
            enabled: !win.reduced
            NumberAnimation { duration: 135; easing.type: Easing.OutCubic }
        }
        color: lit ? win.brandFill : win.paper
        Glyph {
            width: petal.width > 36 ? 24 : 20; height: width
            anchors.centerIn: parent; sign: petal.sign
            tint: petal.lit ? win.brandInk : win.ink
        }
    }
    component FormButton: Button {
        id: button
        property bool selected: false
        property bool plain: false
        property bool grouped: false
        property bool centered: false
        property string glyph: ""
        property bool showGlyph: true
        property string detail: ""
        property bool largeBadge: false
        property bool badge: !!glyph && !!text && !grouped
        property bool paired: false
        property bool trailing: false
        property bool chevron: false
        readonly property bool tight: width < 170
        property bool selectionMark: false
        property int batch: -1
        property bool feature: false
        readonly property real hoverPhase: hoverSpring.value
        Spring {
            id: hoverSpring; k: 340; damping: 23; tolerance: .004
            target: button.down ? -.56 : button.hovered ? 1 : 0
        }
        readonly property color foreground: selected ? win.accentInk : feature ? win.coolInk : win.ink
        focusPolicy: Qt.StrongFocus
        hoverEnabled: true
        padding: 0
        // The parent blocks input during reveal. That must not dim enabled actions
        // or briefly describe real devices and windows as unavailable.
        property bool actionAvailable: true
        enabled: actionAvailable
        opacity: actionAvailable ? 1 : .63
        Accessible.name: detail ? text + ", " + detail : text
        Accessible.selected: selected
        background: Rectangle {
            radius: Math.max(4, Math.min(height/2, (button.text === "" && button.batch < 0 ? height/2
                : button.grouped ? 18 : button.selected && button.badge ? Math.min(height/2,28)
                : button.batch >= 0 ? 23 : 18) - button.hoverPhase * 9))
            Behavior on radius { enabled: !win.reduced; NumberAnimation { duration: 85 } }
            topLeftRadius: button.paired && button.trailing ? 6 : radius
            bottomLeftRadius: topLeftRadius
            topRightRadius: button.paired && !button.trailing ? 6 : radius
            bottomRightRadius: button.selected && !button.grouped ? 6 : topRightRadius
            color: button.selected ? win.accent : button.feature ? win.cool
                : button.plain ? "transparent" : button.batch >= 0 ? win.tileBase : win.tray
            border.color: button.selected ? button.foreground : win.brandFill
            border.width: button.activeFocus && !button.grouped ? 2 : 0
            Rectangle {
                anchors.fill: parent
                topLeftRadius: parent.topLeftRadius; bottomLeftRadius: parent.bottomLeftRadius
                topRightRadius: parent.topRightRadius; bottomRightRadius: parent.bottomRightRadius
                color: button.foreground
                opacity: button.down ? .14 : button.hovered ? .08 : 0
                Behavior on opacity { enabled: !win.reduced; NumberAnimation { duration: button.down ? 45 : 115; easing.type: Easing.OutCubic } }
            }
            Rectangle {
                visible: button.selectionMark
                anchors.left: parent.left
                anchors.leftMargin: 3
                anchors.verticalCenter: parent.verticalCenter
                width: 3; radius: 1.5
                color: button.foreground
                height: button.selected ? 16 : 6
                opacity: button.selected ? .85 : 0
                Behavior on height { enabled: !win.reduced; NumberAnimation { duration: 125; easing.type: Easing.OutCubic } }
                Behavior on opacity { enabled: !win.reduced; NumberAnimation { duration: 95 } }
            }
        }
        contentItem: Item {
            Petal {
                visible: button.badge && button.showGlyph
                x: button.tight ? 6 : 9; anchors.verticalCenter: parent.verticalCenter
                width: button.tight || button.height < 45 ? 30 : 34; height: width
                sign: button.glyph; lit: button.selected; pressed: button.down
                color: lit ? win.brandFill : button.batch >= 0 ? win.tray : win.paper
                rotation: (win.reduced ? 0 : (button.glyph === "palette" ? 24 : -10) * button.hoverPhase)
                scale: 1 + .105 * button.hoverPhase
            }
            Glyph {
                visible: !button.badge && button.showGlyph && button.glyph !== ""
                x: button.text ? 9 : (parent.width-width)/2
                y: win.pixel((parent.height-height)/2)
                width: 20; height: 20
                sign: button.glyph; tint: button.foreground
                transformOrigin: button.glyph === "close" ? Item.Center : Item.TopLeft
                rotation: button.glyph === "close" && !win.reduced ? 90 * button.hoverPhase : 0
                // Press the mark alone. Keep the hit area and adjacent type fixed.
                transform: Translate {
                    y: button.down && !win.reduced && button.glyph !== "close" ? 1 : 0
                    Behavior on y { enabled: !win.reduced; NumberAnimation { duration: 100; easing.type: Easing.OutCubic } }
                }
            }
            Label {
                visible: button.text !== ""
                x: button.largeBadge ? 80 : button.grouped || button.centered ? 0 : button.badge ? (button.tight ? 41 : button.height < 45 ? 47 : 52) : button.glyph ? 35 : 14
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: button.detail ? -9 : 0
                font.pixelSize: button.tight ? 12 : button.largeBadge ? 16 : button.detail ? 14 : 13
                horizontalAlignment: button.grouped || button.centered ? Text.AlignHCenter : Text.AlignLeft
                width: button.grouped || button.centered ? parent.width : Math.max(0, parent.width-x-(button.chevron ? 36 : 7))
                text: button.text; color: button.foreground; textFormat: Text.PlainText
                fontSizeMode: button.centered ? Text.HorizontalFit : Text.FixedSize; minimumPixelSize: 10
                font.weight: button.selected || button.detail ? Font.DemiBold : Font.Medium
                elide: Text.ElideRight
            }
            Label {
                visible: !!button.detail
                x: button.largeBadge ? 80 : button.tight ? 41 : 52
                width: Math.max(0,parent.width-x-(button.chevron ? 36 : 7))
                anchors.verticalCenter: parent.verticalCenter; anchors.verticalCenterOffset: 9
                text: button.detail; textFormat: Text.PlainText; font.pixelSize: 12; elide: Text.ElideRight
                color: button.selected || button.feature ? button.foreground : win.muted
            }
            Glyph {
                visible: button.chevron; sign: "next"; tint: button.foreground
                anchors.verticalCenter: parent.verticalCenter
                x: parent.width - 30 + 5 * button.hoverPhase; width: 18; height: 18
            }
        }
        Keys.onReturnPressed: (event) => { if (!event.isAutoRepeat && enabled) clicked(); event.accepted = true }
        Keys.onEnterPressed: (event) => { if (!event.isAutoRepeat && enabled) clicked(); event.accepted = true }
    }
    component SoundActions: Row {
        function focusMic() { micButton.forceActiveFocus(Qt.TabFocusReason) }
        spacing: 4
        FormButton {
            width: (parent.width - 4)/2; height: 48; paired: true
            glyph: win.liveAudio.muted ? "muted" : "volume"
            text: win.liveAudio.muted ? "Включить" : "Выключить"
            Accessible.name: win.liveAudio.muted ? "Включить звук" : "Выключить звук"
            selected: !!win.liveAudio.muted
            onClicked: barState.action("sound-mute")
        }
        FormButton {
            id: micButton
            width: (parent.width - 4)/2; height: 48; paired: true; trailing: true
            glyph: win.liveAudio.micmuted ? "mic-off" : "mic"
            text: "Микрофон"
            actionAvailable: win.liveAudio.micmuted !== undefined
            selected: win.liveAudio.micmuted === false
            Accessible.description: selected ? "Включён" : "Выключен"
            onClicked: barState.action("mic")
        }
    }
    component Summary: Rectangle {
        id: summary
        required property string sign
        required property string title
        required property string note
        property bool lit: false
        height: 72; radius: 29; bottomRightRadius: 9
        color: lit ? win.accent : win.tray
        Petal {
            x: 10; anchors.verticalCenter: parent.verticalCenter; width: 40; height: 40
            sign: summary.sign; lit: summary.lit
        }
        Label {
            x: 62; y: 13; width: parent.width - x - 12
            text: summary.title; color: summary.lit ? win.accentInk : win.ink
            font.pixelSize: 15; font.weight: Font.DemiBold; elide: Text.ElideRight
        }
        Label {
            x: 62; y: 38; width: parent.width - x - 12
            text: summary.note; color: summary.lit ? win.accentInk : win.muted
            elide: Text.ElideRight
        }
    }
    component ActionPair: Rectangle {
        id: pair
        property alias firstText: firstButton.text
        property alias firstEnabled: firstButton.actionAvailable
        property alias secondText: secondButton.text
        property alias secondVisible: secondButton.visible
        signal firstClicked()
        signal secondClicked()
        function focusFirst() { firstButton.forceActiveFocus(Qt.TabFocusReason) }
        function focusSecond() { secondButton.forceActiveFocus(Qt.TabFocusReason) }
        property bool primaryLast: false
        readonly property real cell: (width - 6) / 2
        width: parent.width; height: 46
        radius: 22; color: win.tray
        FormButton {
            id: firstButton
            onClicked: pair.firstClicked()
            x: 3; y: 3; width: secondButton.visible ? pair.cell : pair.width - 6; height: pair.height - 6
            grouped: true; plain: true
            selected: !pair.primaryLast && actionAvailable
            KeyNavigation.right: secondButton.visible && secondButton.enabled ? secondButton : null
        }
        FormButton {
            id: secondButton
            onClicked: pair.secondClicked()
            x: 3 + pair.cell; y: 3; width: pair.cell; height: pair.height - 6
            grouped: true; plain: true
            selected: pair.primaryLast && actionAvailable
            KeyNavigation.left: firstButton.enabled ? firstButton : null
        }
        Rectangle {
            readonly property bool secondFocused: secondButton.visible && secondButton.activeFocus
            x: secondFocused ? secondButton.x : firstButton.x
            y: 3; width: secondFocused ? secondButton.width : firstButton.width
            height: firstButton.height; radius: 18
            visible: secondFocused || firstButton.activeFocus
            color: "transparent"; border.color: win.seam; border.width: 2
            Behavior on x { enabled: visible && !win.reduced; NumberAnimation { duration: 115; easing.type: Easing.OutCubic } }
        }
    }
    component PowerOption: FormButton {
        batch: 0
        feature: powerAction === "suspend"
        id: option
        required property string powerAction
        width: parent.width; height: 43
        showGlyph: win.powerOrigin !== option || win.powerProgress === 0
        onClicked: win.choosePower(option)
    }

    function firstAnchor() { return anchorsModel.itemAt(0) }
    Row {
        id: anchorBar
        x: 22; y: 14; height: 40; spacing: 6
        visible: win.anchored && !win.dockMode
        z: 3
        onWidthChanged: win.updateInput()
        Repeater {
            id: anchorsModel
            model: [
                { page: "workspaces", label: "Столы", glyph: "workspace" },
                { page: "overview", label: "Обзор", glyph: "overview" },
                { page: "shelf", label: "Приложения", glyph: "search" },
                { page: "quickSettings", label: "Параметры", glyph: "clock" },
                { page: "layouts", label: "Раскладка", glyph: "layout" },
                { page: "power", label: "Питание", glyph: "power" }
            ].filter(entry => win.has(entry.page) && !(entry.page === "layouts" && win.has("quickSettings")) && !(entry.page === "power" && win.has("quickSettings")))
            FormButton {
                required property var modelData
                objectName: "anchor-" + modelData.page
                width: win.anchorWidth; height: 40
                selected: modelData.page === "workspaces" ? !win.requested || win.page === modelData.page : win.requested && win.page === modelData.page
                text: modelData.page === "quickSettings" ? win.clockValue : modelData.label; glyph: modelData.glyph
                Accessible.name: modelData.label + (modelData.page === "quickSettings" ? " · " + win.clockValue : "")
                onClicked: win.open(modelData.page, this)
            }
        }
        FormButton {
            id: activeChip
            width: Math.min(130, Math.max(68, win.width * .19)); height: 40
            visible: win.has("shelf") && !!win.activeClient
            text: win.activeClient?.title || ""
            glyph: "window"
            Accessible.description: "Текущее окно"
            onClicked: {
                if (win.requested) win.closePanel(true)
                if (win.activeClient) bridge.activateWindow(win.activeClient.id)
            }
        }
    }

    Shape {
        anchors.fill: parent
        visible: win.progress > 0 && !win.materialActive
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: "transparent"
            fillColor: win.composited ? "#10000000" : "transparent"
            PathSvg { path: win.outline(-5, 6) }
        }
        ShapePath {
            strokeColor: "transparent"
            fillColor: win.composited ? "#21000000" : "transparent"
            PathSvg { path: win.outline(-2, 4) }
        }
        ShapePath {
            strokeColor: "transparent"
            fillColor: win.seam
            PathSvg { path: win.outline(0, 0) }
        }
        ShapePath {
            strokeColor: "transparent"
            fillColor: win.paper
            PathSvg { path: win.outline(1, 0) }
        }
    }

    component PanelTitle: Item {
        id: title
        required property string caption
        required property int size
        property bool identity: false
        readonly property bool wide: identity && win.desiredWidth >= 480 && width >= 480
        property bool reserveClose: false
        property string route: win.page
        implicitWidth: Math.ceil(titleMeasure.advanceWidth) + 54
        TextMetrics { id: titleMeasure; text: title.caption; font: titleLabel.font }
        height: win.contentTop
        Item {
            x: win.contentInset - 2; y: win.dockMode ? 10 : 15
            width: 50; height: 50
            FormaBloom {
                anchors.fill: parent; fill: win.brandFill
                phase: flower.value
                twist: title.route === "calendar" ? calendarMotion.value * 2.5 :
                       title.route === "controls" ? 52 * pages.value : 0
            }
            Glyph {
                anchors.centerIn: parent; width: 25; height: width; tint: win.brandInk
                visible: !title.identity && title.route !== "calendar"
                sign: ({overview:"overview", workspaces:"overview", sound:"volume", quickSettings:"palette",
                    layouts:"layout", controls:"controls", shelf:"search", power:"power", network:"ethernet",
                    notifications:"bell"})[title.route] || "forma"
            }
            Label {
                visible: title.identity || title.route === "calendar"
                anchors.centerIn: parent
                text: title.identity ? (barState.data.initial || "?") : win.today.getDate()
                font.weight: Font.Bold; font.pixelSize: 21; color: win.brandInk
            }
        }
        CenterTools {
            visible: title.wide; width: 160; height: 37
            x: parent.width-width-64; y: 17
        }
        Label {
            visible: title.identity; x: titleLabel.x; y: 39; width: titleLabel.width
            text: "NixOS" + (win.systemStats.uptime ? " · в сети " + win.systemStats.uptime : "")
            font.pixelSize: 12; color: win.muted; elide: Text.ElideRight
        }
        Label {
            id: titleLabel
            x: win.contentInset + 59; y: title.identity ? 3 : win.dockMode ? 13 : 18
            height: 44; verticalAlignment: Text.AlignVCenter
            width: Math.max(0, parent.width - x - (title.wide ? 168 : 0) - (title.reserveClose ? 65 : win.contentInset))
            text: title.caption
            font.pixelSize: title.size
            fontSizeMode: Text.HorizontalFit; minimumPixelSize: 15
            font.weight: Font.DemiBold; font.letterSpacing: -.65; elide: Text.ElideRight
        }
    }

    // Only the foreground panel owns controls, focus and an X11 input region.
    // An outgoing surface keeps its own cap and landing rect until it contracts.
    component DockSkin: Item {
        id: skin
        required property Item source
        required property rect cap
        required property rect body
        required property real progress
        readonly property bool flushLeft: Math.abs(cap.x - body.x) < 1
        readonly property bool flushRight: Math.abs(cap.x + cap.width - body.x - body.width) < 1
        readonly property real r: source?.materialRadius || 0
        readonly property real shapeX: win.mix(cap.x + r, body.x, win.spread(progress))
        readonly property real shapeY: win.mix(cap.y + cap.height, body.y, progress)
        readonly property real shapeW: win.mix(cap.width - 2 * r, body.width, win.spread(progress))
        readonly property real shapeH: body.height * progress * (.72 + .28 * progress)
        anchors.fill: parent
        visible: !!source && progress > 0
        function outline(inset, drop) {
            if (!source || progress <= 0) return ""
            const s = cap
            const r = Math.max(0, source.materialRadius - inset)
            const capLeft = s.x + inset, capTop = s.y + inset + drop
            const capRight = s.x + s.width - inset, capBottom = s.y + s.height - inset + drop
            const left = shapeX + inset, top = shapeY + inset + drop
            const right = shapeX + shapeW - inset, bottom = Math.max(top, shapeY + shapeH - inset + drop)
            const corner = Math.min(34 - inset + 36 * (1-progress), (bottom - top) / 2.1, (right-left)/2)
            // The rising edge of each shoulder starts at the corresponding button edge.
            // With no body the two shoulders form the original button's bottom corners.
            const join = Math.min(60 + drop, top)
            const rightLip = capRight - r * (1 - progress)
            const leftLip = capLeft + r * (1 - progress)
            const rightShoulder = win.clamp(rightLip + 21 * progress, left + corner, right - corner)
            const leftShoulder = win.clamp(leftLip - 21 * progress, left + corner, right - corner)
            const rightJoin = flushRight
                ? ` L ${right} ${top+corner}`
                : ` Q ${capRight} ${capBottom} ${rightLip} ${capBottom} V ${join}`
                    + ` C ${rightLip} ${top} ${win.mix(rightLip,rightShoulder,.64)} ${top} ${rightShoulder} ${top}`
                    + ` H ${right-corner} Q ${right} ${top} ${right} ${top+corner}`
            const leftJoin = flushLeft
                ? ` L ${capLeft} ${capBottom - r}`
                : ` Q ${left} ${top} ${left+corner} ${top} H ${leftShoulder}`
                    + ` C ${win.mix(leftLip,leftShoulder,.64)} ${top} ${leftLip} ${top} ${leftLip} ${join}`
                    + ` V ${capBottom} Q ${capLeft} ${capBottom} ${capLeft} ${capBottom - r}`
            return `M ${capLeft + r} ${capTop} H ${capRight - r} Q ${capRight} ${capTop} ${capRight} ${capTop + r}` +
                ` V ${capBottom - r}` + rightJoin +
                ` V ${bottom - corner} Q ${right} ${bottom} ${right - corner} ${bottom}` +
                ` H ${left + corner} Q ${left} ${bottom} ${left} ${bottom - corner} V ${top + corner}` +
                leftJoin +
                ` V ${capTop + r} Q ${capLeft} ${capTop} ${capLeft + r} ${capTop} Z`
        }

        Item {
            y: 60
            width: parent.width; height: parent.height - y
            clip: true
            visible: win.composited
            Shape {
                y: -parent.y
                width: parent.width; height: win.height
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeColor: "transparent"; fillColor: "#2b000000"
                    PathSvg { path: skin.outline(0, 4) }
                }
            }
        }
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: "transparent"
                fillColor: win.seam
                PathSvg { path: skin.outline(0, 0) }
            }
            ShapePath {
                strokeColor: "transparent"
                fillColor: win.paper
                PathSvg { path: skin.outline(skin.progress, 0) }
            }
        }
        FormaDockFace {
            x: skin.cap.x; y: skin.cap.y
            width: skin.cap.width; height: skin.cap.height
            sign: skin.source?.sign || ""
            shown: skin.source?.shown || ""
            ink: win.ink
            labelSize: skin.source?.compact ? 12 : 13
            labelWeight: skin.source?.labelWeight || Font.Normal
        }

    }
    Item { id: departures; anchors.fill: parent; enabled: false }
    Component {
        id: departure
        DockSkin {
            id: departing
            property string route
            property string caption
            property int titleSize
            property real titleWidth
            PanelTitle {
                x: departing.shapeX; y: departing.shapeY
                width: departing.shapeW
                caption: departing.caption; size: departing.titleSize; route: departing.route
                // Never put a half-covered title behind a neighbour growing over this route.
                visible: departing.shapeH >= 76 && departing.shapeW >= departing.titleWidth + 2 * win.contentInset
                    && (win.progress === 0 || departing.shapeX + departing.shapeW <= win.shapeX || departing.shapeX >= win.shapeX + win.shapeW)
            }
            function discard() {
                exitMotion.stop()
                visible = false
                destroy()
            }
            NumberAnimation {
                id: exitMotion
                target: departing; property: "progress"; to: 0
                easing.type: Easing.OutCubic
                onFinished: departing.discard()
            }
            Component.onCompleted: {
                exitMotion.duration = Math.max(50, Math.round(188 * Math.sqrt(progress)))
                exitMotion.start()
            }
        }
    }
    DockSkin {
        source: win.materialAnchor
        cap: win.materialRect
        body: Qt.rect(win.panelX, win.panelY, win.panelW, win.panelH)
        progress: win.progress
    }

    // Keep the close target at its landed position while the contour grows around it.
    FormButton {
        id: closeButton
        objectName: "closePanel"
        readonly property bool insideContour: {
            if (!win.dockMode) return true
            const verticalGap = Math.min(y - win.shapeY, win.shapeY + win.shapeH - y - height)
            // Stay inside the rounded corners and the one-pixel outline.
            const sideGap = Math.max(1, 23 - verticalGap)
            return verticalGap >= 1 && x >= win.shapeX + sideGap
                && x + width <= win.shapeX + win.shapeW - sideGap
        }
        z: panel.z + 1
        x: win.panelX + win.panelW - win.contentInset - width
        y: win.panelY + (win.dockMode ? 16 : 18)
        width: 38; height: 38
        visible: win.requested && panel.exposed && insideContour
        enabled: win.requested
        focusPolicy: win.interactive || activeFocus ? Qt.StrongFocus : Qt.NoFocus
        glyph: "close"; Accessible.name: "Закрыть панель"
        onClicked: win.closePanel(true)
    }

    Item {
        id: panel
        readonly property bool exposed: win.dockMode ? win.progress > 0 && win.showHeading : win.interactive
        x: win.dockMode ? win.shapeX : win.panelX
        y: win.dockMode ? win.shapeY : win.panelY
        width: win.dockMode ? win.shapeW : win.panelW
        height: win.dockMode ? win.shapeH : win.panelH
        // The text field can take keyboard focus before the contour fits its content.
        // The body's pointer input and its other controls still wait for the landing.
        visible: exposed || win.searchAcceptsInput
        opacity: exposed ? 1 : 0
        enabled: win.interactive || win.searchAcceptsInput
        objectName: "surface"

        PanelTitle {
            id: heading
            width: parent.width
            reserveClose: closeButton.visible
            identity: win.inCenter
            visible: !identity || width >= Math.min(win.panelW-1, 323)
            size: identity ? (win.desiredWidth < 500 ? 18 : 20) : win.desiredWidth < 355 ? 20 : win.desiredWidth < 400 ? 23 : 26
            caption: ({workspaces: "Рабочие столы", overview: "Пространства", shelf: "Приложения",
                quickSettings: "Настройки Forma", controls: win.compactControls ? "Быстрые настройки" : "Центр управления", layouts: "Раскладка окон", calendar: "Календарь", network: "Сеть и VPN", sound: "Звук", notifications: "Уведомления", power: win.powerChoice ? powerTitle(win.powerChoice) : "Питание"})[win.page] || "Forma"
        }

        Flickable {
            id: workspacePage
            visible: (win.page === "workspaces" || win.page === "overview") && win.revealBody(grid.firstRowHeight)
            x: win.contentInset; y: win.contentTop; width: panel.width - x * 2
            height: win.openingContent ? Math.min(win.bodyViewport, grid.firstRowHeight) : win.bodyViewport
            contentWidth: width
            contentHeight: workspaceContent.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar { policy: win.interactive ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff }
            Column {
                id: workspaceContent
                width: workspacePage.width
                spacing: 10
                Grid {
                    id: grid
                    width: workspaceContent.width
                    columns: (win.dockMode ? win.desiredWidth - win.contentInset * 2 : width) < 410
                        || (win.dockMode && desks.count === 2) ? 2 : 3
                    readonly property int firstRowHeight: desks.count ? (win.dockMode ? 128 : win.compactHeight ? 88 : 108) : 26
                    spacing: 9
                    Repeater {
                        id: desks
                        model: workspaceCards
                        FormButton {
                            id: desk
                            batch: index
                            required property var workspaceData
                            required property int index
                            objectName: "workspace-" + index
                            width: win.pixel((grid.width - (grid.columns - 1) * grid.spacing) / grid.columns)
                            height: grid.firstRowHeight
                            selected: workspaceData.focused
                            Accessible.name: workspaceData.label || workspaceData.name
                            Accessible.description: workspaceData.focused ? "Текущий стол" : workspaceData.output
                            onClicked: bridge.activateWorkspace(workspaceData.name)
                            Keys.onLeftPressed: (event) => { win.focusDesk(index - 1); event.accepted = true }
                            Keys.onRightPressed: (event) => { win.focusDesk(index + 1); event.accepted = true }
                            Keys.onUpPressed: (event) => { win.focusDesk(index - grid.columns); event.accepted = true }
                            Keys.onDownPressed: (event) => { win.focusDesk(index + grid.columns); event.accepted = true }
                            contentItem: Item {
                                Rectangle {
                                    id: miniature
                                    x: 10; y: 10; width: parent.width - 20; height: parent.height - 56
                                    radius: 14; color: win.tileBase
                                    border.width: 1; border.color: win.edge
                                    clip: true
                                    Repeater {
                                        model: bridge.windowRows.filter(item => item.workspaceName === desk.workspaceData.name && item.rect && desk.workspaceData.rect)
                                        Rectangle {
                                            required property var modelData
                                            readonly property var space: desk.workspaceData.rect
                                            readonly property var frame: modelData.rect
                                            x: win.pixel((frame.x - space.x) * miniature.width / Math.max(1,space.width))
                                            y: win.pixel((frame.y - space.y) * miniature.height / Math.max(1,space.height))
                                            width: win.pixel(frame.width * miniature.width / Math.max(1,space.width))
                                            height: win.pixel(frame.height * miniature.height / Math.max(1,space.height))
                                            radius: 13; bottomRightRadius: 5
                                            color: modelData.id === bridge.activeWindowId ? win.brandFill : win.cool
                                            Glyph {
                                                anchors.centerIn: parent; width: 22; height: width
                                                visible: parent.width >= 32 && parent.height >= 32
                                                sign: "window"
                                                tint: parent.modelData.id === bridge.activeWindowId ? win.brandInk : win.coolInk
                                            }
                                            border.width: modelData.id === bridge.trailWindowId ? 2 : 1
                                            border.color: modelData.id === bridge.trailWindowId ? win.accent : win.seam
                                            z: modelData.focused ? 1 : 0
                                        }
                                    }
                                }
                                Label {
                                    x: 15; y: parent.height - 40; width: parent.width - 30
                                    text: desk.workspaceData.label || desk.workspaceData.name
                                    color: desk.foreground
                                    font.bold: true; font.pixelSize: 14; elide: Text.ElideRight
                                }
                                Label {
                                    x: 15; y: parent.height - 23; width: parent.width - 30
                                    text: desk.workspaceData.focused ? "Сейчас" : desk.workspaceData.urgent ? "Требует внимания" : desk.workspaceData.output
                                    font.pixelSize: 11; color: desk.selected ? desk.foreground : win.muted; elide: Text.ElideRight
                                }
                            }
                        }
                    }
                }
                Label {
                    visible: !bridge.available
                    width: parent.width; height: visible ? 44 : 0
                    text: bridge.availability
                    wrapMode: Text.Wrap
                    color: win.muted
                }
                FormButton {
                    id: trace
                    objectName: "trailReturn"
                    visible: bridge.hasTrail || bridge.trailUnavailable
                    actionAvailable: bridge.hasTrail
                    width: parent.width; height: 54
                    selected: false
                    Accessible.name: "Вернуться к задаче"
                    Accessible.description: bridge.taskLabel
                    onClicked: bridge.returnToTask()
                    contentItem: Item {
                        Petal { x: 9; y: 9; width: 36; height: 36; lit: trace.actionAvailable; sign: "return" }
                        Label { x: 56; y: 8; text: trace.actionAvailable ? "Вернуться к задаче" : "Исходное окно недоступно"; color: trace.foreground; font.bold: true }
                        Label { x: 56; y: 29; width: parent.width - 91; visible: trace.actionAvailable; text: bridge.taskLabel; color: trace.foreground; elide: Text.ElideRight }
                        Glyph {
                            x: parent.width - 30 - (trace.down && !win.reduced ? 3 : 0)
                            y: 17; width: 18; height: 18; tint: trace.foreground; sign: "arrow"
                            Behavior on x { enabled: !win.reduced; NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
                        }
                    }
                }
                Label {
                    width: parent.width
                    text: "Окна  ·  " + windowList.count
                    font.pixelSize: 13; font.weight: Font.DemiBold; color: win.muted
                    elide: Text.ElideRight
                }
                Column {
                    width: parent.width; spacing: 5
                    visible: windowList.count > 0
                    Repeater {
                        id: windowList
                        model: bridge.windowRows.filter(item => item.workspaceName === bridge.activeWorkspace)
                        FormButton {
                          required property var modelData
                          width: parent.width; height: 52
                          selected: modelData.id === bridge.activeWindowId
                          glyph: "window"
                          text: modelData.title || modelData.app
                          detail: modelData.title && modelData.app && modelData.title !== modelData.app ? modelData.app : ""
                          onClicked: bridge.activateWindow(modelData.id)
                        }
                    }
                }
            }
            Rectangle {
                id: marker
                parent: workspacePage.contentItem
                visible: false
                height: 3; radius: 1.5
                color: win.brandFill
                Behavior on x { enabled: win.animateMarker; NumberAnimation { duration: 230; easing.type: Easing.OutCubic } }
                Behavior on y { enabled: win.animateMarker; NumberAnimation { duration: 230; easing.type: Easing.OutCubic } }
                Behavior on width { enabled: win.animateMarker; NumberAnimation { duration: 230; easing.type: Easing.OutCubic } }
            }
        }
        Flickable {
            visible: win.statusPage && win.revealBody(42)
            x: win.contentInset; y: win.contentTop; width: panel.width - x*2
            height: win.bodyViewport
            contentWidth: width
            contentHeight: statusContent.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            Column {
                id: statusContent
                width: parent.width; spacing: 9
                Summary {
                    width: parent.width
                    visible: win.page !== "sound"
                    sign: win.page === "network" ? (win.liveNetwork.type === "wifi" ? "wifi" : win.connected ? "ethernet" : "offline") : "bell"
                    title: win.page === "network" ? (win.liveNetwork.name || win.liveNetwork.label || "Нет подключения")
                        : win.liveNotifications.paused ? "Не беспокоить" : "Уведомления включены"
                    note: win.page === "network" ? (win.liveNetwork.vpn ? "VPN подключён" : "VPN не подключён") : win.notificationCount
                    lit: win.page === "network" ? !!win.liveNetwork.vpn : !!win.liveNotifications.paused
                }
                Label {
                    visible: win.page === "sound"
                    width: parent.width; wrapMode: Text.Wrap; maximumLineCount: 2
                    text: win.liveAudio.device || "Устройство вывода"
                    color: win.muted; font.pixelSize: 14; elide: Text.ElideRight
                }
                VolumeControl { width: parent.width; visible: win.page === "sound"; height: visible ? 79 : 0 }
                SoundActions { id: directAudio; width: parent.width; visible: win.page === "sound" }
                FormButton {
                    id: statusPrimary
                    chevron: win.page !== "notifications"
                    glyph: win.page === "notifications" ? "night" : "controls"
                    selected: win.page === "notifications" && !!win.liveNotifications.paused
                    width: parent.width; height: 42
                    text: win.page === "network" ? "Открыть сетевые подключения"
                        : win.page === "sound" ? "Открыть микшер"
                        : (win.liveNotifications.paused ? "Выключить «Не беспокоить»" : "Включить «Не беспокоить»")
                    onClicked: {
                        if (win.page === "notifications") barState.action("notifications-pause")
                        else {
                            const action = win.page === "network" ? "network-settings" : "sound-mixer"
                            if (barState.action(action)) win.closePanel(true)
                        }
                    }
                }
                FormButton {
                    width: parent.width; height: visible ? 42 : 0
                    visible: win.page === "notifications"
                    actionAvailable: (win.liveNotifications.historyLength || 0) > 0
                    glyph: "return"; text: "Показать последнее уведомление"
                    onClicked: barState.action("notifications-last")
                }
            }
        }
        Flickable {
            id: centerViewport
            visible: win.page === "controls" && win.revealBody(46)
                && (!win.fullCenter || panel.width >= Math.min(win.panelW-1, 392))
            x: win.contentInset; y: win.contentTop; width: panel.width - x*2
            height: win.bodyViewport; contentWidth: width
            contentHeight: centerContent.implicitHeight
            clip: true; boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
            Column {
                id: centerContent
                width: parent.width; spacing: 12
                CenterTools {
                    visible: win.fullCenter && win.desiredWidth < 480
                    width: parent.width; height: 38
                }
                ChoiceRail {
                    id: centerTabs
                    objectName: "controlTabs"
                    width: parent.width; height: 46
                    labels: win.fullCenter ? (width < 345 ? ["Обзор","Звук","Тема","Уведомления"]
                        : ["Управление","Звук","Оформление","Уведомления"]) : [win.detailed ? "Сводка" : "Быстро", "Звук", "Тема", "Уведомления"]
                    current: win.controlTab
                    onPicked: index => win.controlTab = index
                }
                Grid {
                    visible: win.fullCenter && win.controlTab === 0
                    width: parent.width; columns: 2; spacing: 6
                    Repeater {
                        model: [
                            ["Интернет","wifi","wifi","network-page"],
                            ["Bluetooth","bluetooth","bluetooth","bluetooth-page"],
                            ["Не беспокоить","bell","notifications-pause",""],
                            ["Ночной свет","night","night","display-page"],
                            ["Тёмная тема","palette","theme-toggle","appearance"],
                            ["Без сна","coffee","caffeine",""],
                            ["Автотайлинг","overview","autotiling","windows-page"],
                            ["Микрофон","mic","mic","sound-settings"]
                        ]
                        FormButton {
                            id: tile
                            required property int index
                            batch: index
                            feature: index === 0 && !selected && win.liveNetwork.type === "ethernet"
                            // Sequential rounded ends fan into place under the moving edge.
                            readonly property real wave: win.reduced ? 1 : win.clamp((flower.value - .045 * index) * 1.65, 0, 1)
                            transform: Translate { y: win.interactive ? 0 : (1 - tile.wave) * 15 }
                            required property var modelData
                            readonly property string actionKey: modelData[2]
                            readonly property var flags: win.switches
                            readonly property bool paused: win.liveNotifications.paused ?? flags.dnd ?? false
                            width: (parent.width - 6) / 2; height: index < 2 && win.desiredWidth >= 410 ? 76 : 61
                            opacity: win.openingContent && parent.y+y+height > centerViewport.height ? 0 : actionAvailable ? 1 : .73
                            text: actionKey === "wifi" ? (tight ? (selected ? "Wi-Fi вкл." : "Wi-Fi выкл.") : selected ? "Wi-Fi включён" : "Wi-Fi выключен") : modelData[0]
                            glyph: actionKey === "mic" && !selected ? "mic-off" :
                                   actionKey === "wifi" && win.liveNetwork.type === "ethernet" ? "ethernet" : modelData[1]
                            selected: actionKey === "wifi" ? !!(flags.wifi ?? win.liveNetwork.wifi)
                                : actionKey === "bluetooth" ? !!flags.bt
                                : actionKey === "mic" ? win.liveAudio.micmuted === false
                                : actionKey === "theme-toggle" ? (flags.dark ?? win.dark)
                                : actionKey === "notifications-pause" ? paused : !!flags[actionKey]
                            actionAvailable: actionKey === "bluetooth" ? !!flags.bt_present
                                : actionKey !== "mic" || win.liveAudio.micmuted !== undefined
                            detail: actionKey === "wifi" ? (win.liveNetwork.label || (selected ? "Поиск сети" : "Нет сети")) + (win.liveNetwork.vpn ? " · VPN" : "")
                                : actionKey === "autotiling" ? (selected ? "Спираль" : "Вручную")
                                : actionKey === "bluetooth" && !actionAvailable ? "Нет адаптера"
                                : actionKey === "bluetooth" && flags.bt_device ? flags.bt_device
                                : actionKey === "notifications-pause" ? (paused ? "Приостановлены" : "Уведомления")
                                : actionKey === "night" && selected ? "Тёплые тона"
                                : actionKey === "mic" ? (!actionAvailable ? "Недоступен" : selected ? "Включён" : "Выключен")
                                : selected ? "Включено" : "Выключено"
                            onClicked: win.centerAction(actionKey)
                            function secondary() { if (modelData[3]) win.centerAction(modelData[3], true) }
                            TapHandler { acceptedButtons: Qt.RightButton; onTapped: tile.secondary() }
                            Keys.onMenuPressed: secondary()
                            ToolTip.visible: hovered && !!modelData[3]
                            ToolTip.delay: 750
                            ToolTip.text: (actionKey === "wifi" ? "Переключить Wi-Fi · " : "") + "ПКМ — параметры"
                        }
                    }
                }
                Row {
                    width: parent.width; spacing: 4
                    visible: win.fullCenter && win.controlTab === 0
                    opacity: !win.openingContent || y+height <= centerViewport.height ? 1 : 0
                    Repeater {
                        model: ["ЦП","ОЗУ","GPU","Диск"]
                        Rectangle {
                            id: meter
                            required property string modelData
                            required property int index
                            property var value: [barState.data.loads?.cpu,barState.data.loads?.ram,
                                win.systemStats.gpu,barState.data.loads?.disk][index]
                            width: (parent.width - 12) / 4; height: 70; radius: 7
                            topLeftRadius: index === 0 ? 20 : 7; bottomLeftRadius: topLeftRadius
                            topRightRadius: index === 3 ? 20 : 7; bottomRightRadius: topRightRadius
                            color: index === 0 ? win.accent : index === 1 ? win.blush : index === 3 ? win.cool : win.tray
                            readonly property color meterInk: index === 0 ? win.accentInk : index === 1 ? win.blushInk : index === 3 ? win.coolInk : win.muted
                            Label {
                                anchors.horizontalCenter: parent.horizontalCenter; y: 7
                                text: meter.modelData + (meter.width >= 98 && meter.index === 2 && win.systemStats.gpu_temp ? " · " + win.systemStats.gpu_temp + "°" : "")
                                color: meter.meterInk; font.pixelSize: 12
                            }
                            Label {
                                color: meter.meterInk; anchors.horizontalCenter: parent.horizontalCenter; y: 22
                                text: meter.value == null ? "—" : meter.value + "%"
                                font.weight: Font.DemiBold; font.pixelSize: 21
                            }
                            Rectangle {
                                x: 12; y: 53; width: parent.width - 24; height: 5; radius: 3; color: Qt.alpha(meter.meterInk,.20)
                                Rectangle {
                                    width: parent.width * win.clamp(meter.value || 0,0,100) / 100
                                    height: 5; radius: 3; color: meter.meterInk
                                    Behavior on width { enabled: !win.reduced; NumberAnimation { duration: 155; easing.type: Easing.OutCubic } }
                                }
                            }
                        }
                    }
                }
                Grid {
                    width: parent.width; columns: 2; spacing: 8
                    visible: win.compactControls
                    Repeater {
                        model: [
                            ["Сеть и VPN","ethernet","network-settings"],
                            ["Не беспокоить","bell","notifications-pause"],
                            ["Ночной свет","night","night"],
                            ["Микрофон","mic","mic"],
                            ["Без сна","coffee","caffeine"],
                            ["Bluetooth","bluetooth","bluetooth"],
                            ["Автотайлинг","overview","autotiling"],
                            ["Раскладка окон","layout","layouts"]
                        ]
                        FormButton {
                            id: quick
                            required property int index
                            required property var modelData
                            batch: index
                            readonly property bool hero: index < 2 && win.desiredWidth >= 450
                            width: (parent.width - 8) / 2
                            height: win.desiredWidth < 450 ? 53 : hero ? 95 : 39
                            feature: index === 1 && !selected
                            detail: !hero ? "" : index === 0 ?
                                ((win.connected ? win.liveNetwork.label || win.liveNetwork.name || "В сети" : "Нет сети")
                                + (win.liveNetwork.vpn ? " · VPN" : ""))
                                : selected ? "Без звука" : "Звук включён"
                            showGlyph: !hero
                            largeBadge: hero
                            Loader {
                                active: quick.hero
                                anchors.fill: parent
                                sourceComponent: Item {
                                    readonly property real open: win.reduced ? 1 :
                                        win.clamp(flower.value * (1 - Math.abs(pages.value)),0,1.08)
                                    FormaBloom {
                                        id: seal
                                        x: 8; width: 63; height: width; anchors.verticalCenter: parent.verticalCenter
                                        fill: quick.foreground; phase: parent.open
                                        twist: quick.hoverPhase * 47
                                    }
                                    Glyph {
                                        anchors.centerIn: seal; width: 30; height: width
                                        sign: quick.index === 1 ? "bell" : win.liveNetwork.type === "wifi" ? "wifi" : win.connected ? "ethernet" : "offline"
                                        tint: quick.selected ? win.accent : quick.feature ? win.cool : win.tileBase
                                    }
                                }
                            }
                            text: tight && modelData[2] === "layouts" ? "Раскладка" : modelData[0]; glyph: modelData[2] === "mic" && win.liveAudio.micmuted ? "mic-off" : modelData[1]
                            actionAvailable: modelData[2] === "bluetooth" ? !!barState.data.toggles?.bt_present
                                : modelData[2] === "mic" ? win.liveAudio.micmuted !== undefined
                                : modelData[2] !== "layouts" || win.has("layouts")
                            chevron: !tight && !hero && ["layouts", "network-settings"].includes(modelData[2])
                            selected: modelData[2] === "notifications-pause" ? !!win.liveNotifications.paused
                                : modelData[2] === "network-settings" ? win.connected
                                : modelData[2] === "mic" ? win.liveAudio.micmuted === false
                                : modelData[2] === "bluetooth" ? !!barState.data.toggles?.bt
                                : !!barState.data.toggles?.[modelData[2]]
                            onClicked: {
                                if (modelData[2] === "layouts") { win.quickOrigin = this; win.powerReturn = "controls"; win.changePage("layouts") }
                                else if (barState.action(modelData[2]) && modelData[2] === "network-settings") win.closePanel(true)
                            }
                        }
                    }
                }
                Column {
                    width: parent.width; spacing: 7; visible: win.detailed && win.controlTab === 0
                    FormButton {
                        width: parent.width; height: 58
                        glyph: win.liveNetwork.type === "wifi" ? "wifi" : win.connected ? "ethernet" : "offline"
                        text: win.liveNetwork.name || win.liveNetwork.label || "Сеть"
                        detail: win.liveNetwork.vpn ? "VPN подключён" : "VPN не подключён"
                        chevron: true
                        onClicked: if (barState.action("network-settings")) win.closePanel(true)
                    }
                    FormButton {
                        width: parent.width; height: 58
                        glyph: "bell"; text: win.liveNotifications.paused ? "Не беспокоить" : "Уведомления"
                        detail: win.notificationCount; chevron: true
                        onClicked: centerTabs.choose(3)
                    }
                    FormButton {
                        width: parent.width; height: 58
                        glyph: win.liveAudio.muted ? "muted" : "volume"
                        text: win.liveAudio.device || "Вывод звука"
                        detail: (win.liveAudio.muted ? "Без звука" : (width < 350 ? "" : "Громкость ") + (win.liveAudio.vol ?? "—") + "%")
                            + (win.liveAudio.micmuted === undefined ? "" : win.liveAudio.micmuted ? "  ·  Микрофон выключен" : "  ·  Микрофон включён")
                        chevron: true; onClicked: centerTabs.choose(1)
                    }
                    FormButton {
                        width: parent.width; height: 58
                        visible: !!barState.data.media?.active
                        glyph: barState.data.media?.playing ? "pause" : "play"
                        text: barState.data.media?.title || "Медиа"
                        detail: barState.data.media?.playing ? "Приостановить" : "Продолжить"
                        onClicked: barState.action("play-pause")
                    }
                }
                Column {
                    width: parent.width; spacing: 8; visible: win.controlTab === 1
                    VolumeControl { width: parent.width; height: 79 }
                    VolumeControl { visible: win.fullCenter; width: parent.width; height: 79; microphone: true }
                    SoundActions { width: parent.width }
                    Row {
                        width: parent.width; spacing: 4; visible: win.fullCenter
                        FormButton {
                            width: (parent.width - 4)/2; height: 44; paired: true
                            glyph: "volume"; text: tight ? "Устройства" : "Устройства звука"
                            onClicked: win.centerAction("sound-settings",true)
                        }
                        FormButton {
                            width: (parent.width - 4)/2; height: 44; paired: true; trailing: true
                            glyph: "controls"; text: "Микшер"
                            onClicked: win.centerAction("sound-mixer",true)
                        }
                    }
                    Label {
                        visible: win.fullCenter
                        text: win.liveAudio.device || "Устройство вывода"
                        textFormat: Text.PlainText
                        width: parent.width; wrapMode: Text.Wrap
                        font.pixelSize: 13; color: win.muted; horizontalAlignment: Text.AlignHCenter
                    }
                    Rectangle {
                        visible: !!win.player.active
                        width: parent.width; height: 92; radius: 30; bottomRightRadius: 10; color: win.blush
                        Image {
                            id: cover; x: 10; y: 12; width: 52; height: 52
                            visible: status === Image.Ready && parent.width > 390
                            source: win.activeCenterTab === 1 ? win.player.art || "" : ""
                            sourceSize.width: 104; fillMode: Image.PreserveAspectCrop; clip: true; asynchronous: true
                        }
                        Item {
                            visible: !cover.visible && parent.width > 390
                            x: 12; y: 11; width: 55; height: width
                            FormaBloom {
                                anchors.fill: parent; fill: win.blushInk
                                phase: win.clamp(1-Math.abs(1-pages.value),0,1.08)
                            }
                            Row {
                                anchors.centerIn: parent; spacing: 3
                                Repeater {
                                    model: [10, 20, 13, 23, 8]
                                    Rectangle {
                                        required property int modelData
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 3; radius: 1.5; color: win.blush
                                        height: win.player.playing ? modelData : 4
                                        Behavior on height { enabled: !win.reduced; NumberAnimation { duration: 170 } }
                                    }
                                }
                            }
                        }
                        Column {
                            x: parent.width > 390 ? 76 : 16; y: 12; width: parent.width - x - playerButtons.width - 16
                            Label { text: win.player.player || "Сейчас играет"; textFormat: Text.PlainText; width: parent.width; elide: Text.ElideRight; color: win.muted; font.pixelSize: 11 }
                            Label { text: win.player.title || ""; textFormat: Text.PlainText; width: parent.width; elide: Text.ElideRight; font.weight: Font.DemiBold; font.pixelSize: 15 }
                            Label { text: win.player.artist || ""; textFormat: Text.PlainText; width: parent.width; elide: Text.ElideRight; color: win.muted; font.pixelSize: 12 }
                        }
                        Row {
                            id: playerButtons; x: parent.width-width-10; y: 17; spacing: 3
                            Repeater {
                                model: ["previous","play-pause","next"]
                                FormButton {
                                    required property string modelData
                                    width: 40; height: 40; selected: modelData === "play-pause"
                                    glyph: selected ? (win.player.playing ? "pause" : "play") : modelData
                                    Accessible.name: selected ? (win.player.playing ? "Пауза" : "Играть") : modelData === "previous" ? "Назад" : "Вперёд"
                                    onClicked: barState.action(modelData)
                                }
                            }
                        }
                        Rectangle {
                            x: 16; y: 72; width: parent.width-32; height: 5; radius: 3; color: win.edge
                            Rectangle { height: 5; width: parent.width*(barState.data["media-pos"] || 0)/100; radius: 3; color: win.brandFill }
                        }
                    }
                    FormButton {
                        visible: !win.fullCenter
                        width: parent.width; height: 54; glyph: "controls"; chevron: true
                        feature: true
                        text: "Микшер"; detail: win.liveAudio.device || "Устройства вывода"
                        onClicked: if (barState.action("sound-mixer")) win.closePanel(true)
                    }
                }
                Column {
                    width: parent.width; spacing: 8; visible: win.controlTab === 2
                    Row {
                        visible: win.fullCenter; width: parent.width; spacing: 4
                        FormButton {
                            width: parent.width - 56; height: 64; glyph: "palette"; chevron: true
                            text: "Обои"; detail: barState.data.theme?.scheme_name || "Выбрать обои"
                            showGlyph: thumb.status !== Image.Ready
                            Image {
                                id: thumb; asynchronous: true; sourceSize.width: 96
                                source: win.activeCenterTab === 2 && barState.data.theme?.thumb ? "file://" + barState.data.theme.thumb : ""
                                x: 9; y: 15; width: 34; height: 34; clip: true; fillMode: Image.PreserveAspectCrop
                            }
                            onClicked: win.centerAction("wallpaper",true)
                        }
                        FormButton {
                            width: 52; height: 64; glyph: "shuffle"; Accessible.name: "Случайные обои"
                            ToolTip.visible: hovered || visualFocus; ToolTip.text: Accessible.name
                            onClicked: win.centerAction("random")
                        }
                    }
                    Row {
                        width: parent.width; spacing: 3
                        Repeater {
                            model: [win.brandFill,win.accent,win.tone("secondary","#cebfd4","#625b71"),
                                win.tone("secondary_container","#4b4358","#e8def8"),win.tone("tertiary","#ebaec2","#7d5260"),
                                win.tone("tertiary_container","#623b49","#ffd8e4"),win.ink]
                            Item {
                                required property int index
                                required property var modelData
                                width: (parent.width-18)/7; height: 52
                                readonly property real unfurl: win.reduced ? 1 :
                                    win.clamp(1 - Math.abs(pages.value - 2) * (1.3 + .28 * index), 0, 1)
                                Rectangle {
                                    anchors.centerIn: parent
                                    width: parent.width; height: 12 + 40 * parent.unfurl
                                    radius: height / 2
                                    topLeftRadius: parent.index % 2 ? 8 : radius
                                    bottomRightRadius: parent.index % 2 ? 8 : radius
                                    color: parent.modelData
                                }
                            }
                        }
                    }
                    Grid {
                        width: parent.width; visible: win.fullCenter; columns: 3; spacing: 4
                        Repeater {
                            model: [["tonal-spot","Тональная"],["vibrant","Яркая"],["expressive","Выразительная"],
                                    ["fidelity","Точная"],["content","Контент"],["rainbow","Радуга"],
                                    ["fruit-salad","Фрукты"],["monochrome","Моно"],["neutral","Нейтральная"]]
                            FormButton {
                                required property var modelData
                                width: (parent.width - 8)/3; height: 40
                                text: modelData[1]; centered: true
                                selected: barState.data.theme?.scheme === modelData[0]
                                selectionMark: selected
                                onClicked: if (!selected) win.centerAction(modelData[0])
                            }
                        }
                    }
                    FormButton {
                        width: parent.width; height: 54; glyph: "night"
                        text: "Тёмная тема"; selected: win.switches.dark ?? win.dark
                        detail: selected ? "Включена" : "Выключена"
                        onClicked: barState.action("theme-toggle")
                    }
                    FormButton {
                        width: parent.width; height: 48; text: win.fullCenter ? "Параметры оформления" : "Обои и палитра"; glyph: "palette"; chevron: true
                        onClicked: if (barState.action("appearance")) win.closePanel(true)
                    }
                    FormButton {
                        width: parent.width; height: 48; text: "Настройки Forma"; glyph: "forma"; chevron: true
                        visible: win.has("quickSettings")
                        id: centerSettings
                        onClicked: { win.settingsFromCenter = true; win.changePage("quickSettings") }
                    }
                }
                Column {
                    width: parent.width; spacing: 8; visible: win.controlTab === 3
                    FormButton {
                        width: parent.width; height: 58; text: "Не беспокоить"; glyph: "night"
                        detail: selected ? "Включено" : "Выключено"
                        selected: !!(win.liveNotifications.paused ?? win.switches.dnd); onClicked: barState.action("notifications-pause")
                    }
                    FormButton {
                        width: parent.width; height: 58; text: "Последнее уведомление"; glyph: "return"
                        visible: !win.fullCenter
                        detail: win.notificationCount
                        actionAvailable: (win.liveNotifications.historyLength || 0) > 0
                        onClicked: barState.action("notifications-last")
                    }
                    FormButton {
                        width: parent.width; height: 44; glyph: "clear"
                        visible: win.fullCenter && win.historyRows.length > 0
                        text: "Очистить историю · " + win.historyRows.length; onClicked: win.centerAction("clear-history")
                    }
                    Item {
                        visible: !win.historyRows.length && (win.fullCenter || !win.liveNotifications.count)
                        width: parent.width; height: 146
                        FormaBloom {
                            id: rest
                            y: 12; width: 84; height: width; anchors.horizontalCenter: parent.horizontalCenter
                            fill: win.cool; phase: win.clamp(1-Math.abs(3-pages.value),0,1.08)
                        }
                        Glyph {
                            anchors.centerIn: rest; sign: "bell"; width: 35; height: width; tint: win.coolInk
                            transform: Rotation {
                                origin.x: 17; origin.y: 5
                                angle: win.reduced ? 0 : win.clamp(pages.speed * 5, -24, 24)
                            }
                        }
                        Label {
                            y: 106; width: parent.width
                            text: barState.data["notif-history"] ? "Нет новых уведомлений" : "История недоступна"
                            color: win.muted; font.pixelSize: 15; font.weight: Font.Medium
                            horizontalAlignment: Text.AlignHCenter
                        }
                    }
                    Repeater {
                        model: win.fullCenter ? win.historyRows : []
                        Row {
                            id: historyRow
                            required property var modelData
                            width: parent.width; height: note.height; spacing: 4
                            function handle(remove) {
                                if (barState.history(modelData.id,remove)) refreshCenter.restart()
                            }
                            Button {
                                id: note
                                width: parent.width-46; height: noteBody.implicitHeight+24
                                padding: 12; focusPolicy: Qt.StrongFocus
                                Accessible.name: "Показать снова · " + historyRow.modelData.summary
                                onClicked: historyRow.handle(false)
                                Keys.onReturnPressed: historyRow.handle(false)
                                Keys.onDeletePressed: historyRow.handle(true)
                                TapHandler { acceptedButtons: Qt.RightButton; onTapped: historyRow.handle(true) }
                                background: Rectangle {
                                    radius: 18; bottomRightRadius: 6
                                    color: note.hovered ? win.edge : win.tray
                                    border.color: win.brandFill; border.width: note.activeFocus ? 2 : 0
                                }
                                contentItem: Column {
                                    id: noteBody; spacing: 3
                                    Label {
                                        width: parent.width; text: historyRow.modelData.app + " · " + historyRow.modelData.ago
                                        elide: Text.ElideRight; textFormat: Text.PlainText
                                        font.pixelSize: 12; color: historyRow.modelData.urgent ? win.brandFill : win.muted
                                    }
                                    Label {
                                        width: parent.width; text: historyRow.modelData.summary; textFormat: Text.PlainText
                                        wrapMode: Text.Wrap; font.weight: Font.DemiBold; font.pixelSize: 14
                                    }
                                    Label {
                                        visible: !!text; width: parent.width; text: historyRow.modelData.body; textFormat: Text.PlainText
                                        wrapMode: Text.Wrap; font.pixelSize: 13
                                    }
                                }
                            }
                            FormButton {
                                width: 42; height: 42; glyph: "close"; Accessible.name: "Удалить уведомление"
                                onClicked: historyRow.handle(true)
                            }
                        }
                    }
                }
                Row {
                    width: parent.width; spacing: 4
                    visible: !win.fullCenter || win.controlTab === 0
                    opacity: !win.fullCenter || !win.openingContent || y+height <= centerViewport.height ? 1 : 0
                    FormButton {
                        width: (parent.width - 4)/2; height: 44; paired: true
                        text: win.fullCenter || win.detailed ? "Быстро" : "Сводка"; glyph: win.fullCenter ? "return" : win.detailed ? "controls" : "overview"
                        onClicked: win.fullCenter ? win.presentCenter(false) : win.expandCenter(!win.detailed)
                    }
                    FormButton {
                        width: (parent.width - 4)/2; height: 44; paired: true; trailing: true
                        text: win.fullCenter ? "Сводка" : tight ? "Система" : "Все настройки"; glyph: win.fullCenter ? "overview" : "arrow"
                        Accessible.name: win.fullCenter ? "Сводка" : "Все системные настройки"
                        onClicked: {
                            if (win.fullCenter) { win.fullCenter = false; win.expandCenter(true) }
                            else win.presentCenter(true)
                        }
                    }
                }
            }
        }
        Flickable {
            visible: win.page === "calendar" && win.revealBody(42)
            x: win.contentInset; y: win.contentTop; width: panel.width - x*2
            height: win.bodyViewport
            contentWidth: width
            contentHeight: dateContent.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
            Column {
                id: dateContent
                width: parent.width
                spacing: 8
                ChoiceRail {
                    id: calendarTabs
                    width: parent.width; height: 38
                    labels: ["Месяц", "Сегодня"]
                    current: win.dayMode ? 1 : 0
                    onPicked: index => win.calendarMode(index === 1, false)
                }
                Column {
                    width: parent.width; spacing: 9; visible: win.dayMode
                    Rectangle {
                        width: parent.width; height: 114; radius: 30; bottomRightRadius: 8
                        color: win.accent
                        FormaBloom {
                            x: 7; y: 5; width: 104; height: width; fill: win.brandFill
                            phase: win.clamp(dayScene.value,0,1.08)
                        }
                        Label {
                            x: 12 + win.pixel(9 * (1 - win.clamp(dayScene.value,0,1)))
                            anchors.verticalCenter: parent.verticalCenter; width: 94
                            text: win.today.getDate(); horizontalAlignment: Text.AlignHCenter
                            color: win.brandInk; font.pixelSize: 58; font.weight: Font.DemiBold; font.letterSpacing: -2
                        }
                        Label {
                            x: 124; y: 30; width: parent.width - x - 8
                            text: win.today.toLocaleDateString(Qt.locale("ru_RU"),"dddd")
                            font.pixelSize: 20; font.weight: Font.DemiBold; color: win.accentInk
                        }
                        Label {
                            x: 124; y: 60; width: parent.width - x - 8
                            text: win.today.toLocaleDateString(Qt.locale("ru_RU"), "MMMM yyyy")
                            font.pixelSize: 15; color: win.accentInk
                        }
                    }
                    FormButton {
                        width: parent.width; height: 42; text: "Показать день в месяце"; glyph: "calendar"
                        onClicked: {
                            win.setMonth(new Date()); win.calendarMode(false, false)
                            calendarTabs.focusCurrent()
                        }
                    }
                }
                Rectangle {
                    width: parent.width; height: 40; visible: !win.dayMode
                    radius: 20; color: win.accent
                    WheelHandler {
                        target: null
                        onWheel: event => {
                            if (event.angleDelta.y) win.advanceMonth(event.angleDelta.y > 0 ? -1 : 1)
                            event.accepted = true
                        }
                    }
                    FormButton {
                        id: calendarPrev
                        width: 40; height: 40
                        objectName: "calendarPrev"
                        Accessible.name: "Предыдущий месяц"
                        plain: true; glyph: "previous"
                        onClicked: win.advanceMonth(-1)
                    }
                    Label {
                        x: 45; width: parent.width - 90; height: 40
                        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                        text: ["Январь","Февраль","Март","Апрель","Май","Июнь","Июль","Август","Сентябрь","Октябрь","Ноябрь","Декабрь"][win.monthCursor.getMonth()] + " " + win.monthCursor.getFullYear()
                        font.pixelSize: 18; font.weight: Font.DemiBold; color: win.accentInk
                        transform: Translate { x: win.pixel(calendarMotion.value * .85) }
                    }
                    FormButton {
                        x: parent.width - width; width: 40; height: 40
                        Accessible.name: "Следующий месяц"
                        plain: true; glyph: "next"
                        onClicked: win.advanceMonth(1)
                    }
                }
                Grid {
                    id: weeks
                    width: parent.width; columns: 7; visible: !win.dayMode
                    readonly property date first: new Date(win.monthCursor.getFullYear(), win.monthCursor.getMonth(), 1)
                    readonly property int offset: (first.getDay() + 6) % 7
                    readonly property int days: new Date(first.getFullYear(), first.getMonth()+1, 0).getDate()
                    transform: Translate { x: -win.pixel(9 * win.clamp(dayScene.value, 0, 1)) }
                    Repeater {
                        model: 7 + Math.ceil((weeks.offset + weeks.days)/7)*7
                        Rectangle {
                            required property int index
                            id: dayCell
                            readonly property int day: index - 6 - weeks.offset
                            readonly property bool current: index >= 7 && win.thisMonth && day === win.today.getDate()
                            readonly property bool weekend: index % 7 > 4
                            width: Math.floor(dateContent.width / 7)
                            height: index < 7 ? 28 : 34
                            radius: 17; bottomRightRadius: 5
                            color: "transparent"
                            FormaBloom {
                                visible: dayCell.current
                                width: 36; height: 36; anchors.centerIn: parent
                                fill: win.brandFill; phase: flower.value; twist: calendarMotion.value * 3
                            }
                            readonly property real offset: index < 7 ? 0 : win.pixel(calendarMotion.value * (.38 + Math.floor(index / 7) * .085))
                            transform: Translate { x: dayCell.offset }
                            Label {
                                anchors.centerIn: parent
                                text: parent.index < 7 ? ["Пн","Вт","Ср","Чт","Пт","Сб","Вс"][parent.index]
                                      : parent.day > 0 && parent.day <= weeks.days ? String(parent.day) : ""
                                color: parent.current ? win.brandInk : parent.weekend ? win.brandFill : parent.index < 7 ? win.muted : win.ink
                                font.pixelSize: parent.index < 7 ? 12 : 14
                                font.weight: parent.current || parent.index < 7 ? Font.DemiBold : Font.Normal
                            }
                        }
                    }
                }
                FormButton {
                    width: parent.width; height: 42
                    text: win.thisMonth ? win.today.toLocaleDateString(Qt.locale("ru_RU"), "dddd, d MMMM") : "Вернуться к текущему месяцу"
                    glyph: win.thisMonth ? "clock" : "return"; chevron: win.thisMonth
                    visible: !win.dayMode
                    onClicked: {
                        if (win.thisMonth) calendarTabs.choose(1)
                        else win.setMonth(win.today)
                    }
                }
            }
        }
        Item {
            id: shelfPage
            readonly property bool exposed: win.page === "shelf" && win.revealBody(46)
            visible: exposed || win.searchAcceptsInput
            opacity: exposed ? 1 : 0
            x: win.contentInset; y: win.contentTop; width: panel.width - x * 2; height: win.bodyViewport
            TextField {
                id: searchInput
                objectName: "applicationSearch"
                width: parent.width; height: 45
                placeholderText: "Найти приложение"
                placeholderTextColor: win.muted
                color: win.ink; leftPadding: 36; rightPadding: 13
                background: Rectangle {
                    radius: 23; color: win.tileBase; border.color: win.edge
                    Rectangle {
                        anchors.fill: parent
                        radius: parent.radius; color: "transparent"; border.color: win.seam; border.width: 2
                        opacity: searchInput.activeFocus ? 1 : 0
                        Behavior on opacity { enabled: !win.reduced; NumberAnimation { duration: 100 } }
                    }
                    Item {
                        x: 11; width: 18; height: width
                        anchors.verticalCenter: parent.verticalCenter
                        Rectangle {
                            x: 1; y: 1; width: 11; height: width
                            radius: width / 2; color: "transparent"; border.width: 1.5
                            border.color: searchInput.activeFocus ? win.seam : win.muted
                        }
                        Rectangle {
                            x: 10; y: 10; width: searchInput.activeFocus ? 7 : 5; height: 1.5
                            radius: 1; rotation: 45; transformOrigin: Item.Left
                            color: searchInput.activeFocus ? win.seam : win.muted
                            Behavior on width { enabled: !win.reduced; NumberAnimation { duration: 115; easing.type: Easing.OutCubic } }
                        }
                    }
                }
                onTextChanged: if (win.searchAcceptsInput) {
                    win.appIndex = 0
                    win.enteredQuery = -1
                    win.expandedApp = ""
                    desktop.search(text)
                }
                Keys.onUpPressed: event => { win.moveResult(-1); event.accepted = true }
                Keys.onDownPressed: event => { win.moveResult(1); event.accepted = true }
                onAccepted: win.activateResult(win.appIndex, false)
            }
            Label {
                visible: (desktop.pending || !desktop.results.length || !appList.fitsFirstResult)
                    && (!win.openingContent || shelfPage.height >= 80)
                y: 56; width: parent.width
                text: desktop.pending || desktop.results.length > 0 ? "Поиск…" : "По этому запросу ничего нет"
                color: win.muted
            }
            ListView {
                id: appList
                objectName: "applicationResults"
                enabled: win.interactive
                y: 56; width: parent.width
                height: win.openingContent ? Math.min(win.resultRowHeight, Math.max(0, parent.height - y))
                    : Math.max(0, parent.height - y)
                // A new match can arrive while the surface still fits only the empty-state label.
                readonly property bool fitsFirstResult: height + 0.001 >= win.resultRowHeight
                visible: fitsFirstResult && !desktop.pending
                model: desktop.results
                spacing: win.resultSpacing; clip: true
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar { policy: win.interactive ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff }
                delegate: Column {
                    id: applicationRow
                    required property var modelData
                    required property int index
                    readonly property var openWindows: win.windowMatches(modelData)
                    width: appList.width; spacing: 3
                    Row {
                        width: parent.width; spacing: 5
                        FormButton {
                            id: resultButton
                            width: openButton.visible ? parent.width - openButton.width - 5 : parent.width
                            height: win.resultRowHeight
                            text: (applicationRow.openWindows.length === 1 ? "К окну · " : applicationRow.openWindows.length > 1 ? "Окна · " : "") + applicationRow.modelData.name
                            glyph: applicationRow.openWindows.length ? "window" : "arrow"
                            selectionMark: true
                            selected: win.appIndex === applicationRow.index
                            Rectangle {
                                x: 4; width: 2; radius: 1; color: win.seam
                                anchors.verticalCenter: parent.verticalCenter
                                height: 19
                                visible: resultButton.selected
                            }
                            Accessible.description: applicationRow.openWindows.length === 1 ? "Перейти к открытому окну" : applicationRow.openWindows.length > 1 ? "Выбрать открытое окно" : "Запустить приложение"
                            onClicked: {
                                win.appIndex = applicationRow.index
                                win.activateResult(applicationRow.index, false)
                            }
                        }
                        FormButton {
                            id: openButton
                            visible: applicationRow.openWindows.length > 0
                            width: 111; height: win.resultRowHeight; text: "Запустить"
                            onClicked: win.activateResult(applicationRow.index, true)
                        }
                    }
                    Repeater {
                        model: win.expandedApp === applicationRow.modelData.id ? applicationRow.openWindows : []
                        FormButton {
                            required property var modelData
                            width: applicationRow.width
                            height: 35; glyph: "return"
                            text: modelData.title + " · " + modelData.workspace
                            onClicked: bridge.activateWindow(modelData.id)
                        }
                    }
                }
            }
        }
        Flickable {
            id: settingsPage
            visible: win.page === "quickSettings" && win.revealBody(43)
            x: win.contentInset; y: win.contentTop; width: panel.width - x * 2
            height: win.openingContent ? Math.min(win.bodyViewport, 43) : win.bodyViewport
            contentWidth: width; contentHeight: settingsContent.implicitHeight
            clip: true; boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar { policy: win.interactive ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff }
            Column {
                id: settingsContent
                width: settingsPage.width; spacing: 7
                FormButton {
                    id: settingsFirst; feature: true
                    width: parent.width; height: 43; glyph: "night"; text: "Тёмная тема"; selected: win.dark
                    Accessible.description: selected ? "Включено" : "Выключено"
                    onClicked: win.dockMode && desktop.palette.mode ? barState.action("theme-toggle") : desktop.setting("dark", !win.dark)
                }
                FormButton {
                    width: parent.width; height: 43; glyph: "clock"; text: "Меньше движения"; selected: win.reduced
                    Accessible.description: selected ? "Включено" : "Выключено"
                    onClicked: desktop.setting("reduced", !desktop.reduced)
                }
                FormButton {
                    width: parent.width; height: 43; glyph: "volume"; text: "Звуки интерфейса"; selected: desktop.sound
                    Accessible.description: selected ? "Включено" : "Выключено"
                    onClicked: desktop.setting("sound", !desktop.sound)
                }
                VolumeControl {
                    visible: desktop.sound
                    interfaceLevel: true
                    width: parent.width; height: 79
                }
                FormButton {
                    width: parent.width; height: 43; glyph: "wifi"; text: "Wi-Fi · " + (desktop.wifi ? "включён" : "выключен"); selected: desktop.wifi
                    actionAvailable: desktop.wifiAvailable && !desktop.wifiBusy
                    onClicked: desktop.setWifi(!desktop.wifi)
                }
                Label {
                    visible: !desktop.wifiAvailable
                    width: parent.width; wrapMode: Text.WordWrap
                    text: "Управление Wi-Fi недоступно"; color: win.muted; font.pixelSize: 11
                }
                Label { text: "Цвет Forma"; color: win.muted; font.weight: Font.DemiBold }
                ChoiceRail {
                    width: parent.width; height: 40
                    readonly property var tones: ["system", "leaf", "iris", "clay"]
                    labels: ["Система", "Лист", "Ирис", "Глина"]
                    current: Math.max(0, tones.indexOf(desktop.tone))
                    tabs: false
                    onPicked: index => desktop.setting("tone", tones[index])
                }
                FormButton {
                    visible: win.has("layouts")
                    width: parent.width; height: 42; text: "Раскладка окон"; glyph: "layout"
                    onClicked: { win.powerReturn = "quickSettings"; win.quickOrigin = this; win.changePage("layouts") }
                }
                FormButton {
                    visible: win.has("power")
                    width: parent.width; height: 42; text: desktop.simulatesPower ? "Питание · симуляция" : "Питание"; glyph: "power"
                    onClicked: { win.powerReturn = "quickSettings"; win.quickOrigin = this; win.changePage("power") }
                }
            }
        }
        Flickable {
            id: layoutsPage
            visible: win.page === "layouts" && win.revealBody(56)
            x: win.contentInset; y: win.contentTop; width: panel.width - x * 2
            height: win.openingContent ? Math.min(win.bodyViewport, 56) : win.bodyViewport
            contentWidth: width; contentHeight: layoutsContent.implicitHeight
            clip: true; boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar { policy: win.interactive ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff }
            Column {
                id: layoutsContent
                width: layoutsPage.width; spacing: 8
                Repeater {
                    id: layoutsRepeater
                    model: [{id: "split", text: "50/50 · Поровну", ratio: 0.5}, {id: "main", text: "65/35 · Шире слева", ratio: 0.65},
                        {id: "single", text: "Одно окно", ratio: 1}, {id: "restore", text: "Вернуть размещение", ratio: 0}]
                    FormButton {
                        id: preset
                        batch: index
                        required property var modelData
                        required property int index
                        readonly property var descriptor: layoutController.options[modelData.id]
                        readonly property bool applied: layoutController.applied === modelData.id
                        readonly property bool draft: layoutController.selected === modelData.id
                        width: layoutsPage.width; height: 56
                        selected: draft
                        selectionMark: draft
                        text: modelData.text
                        actionAvailable: !layoutController.busy && !!descriptor && descriptor.enabled
                        Accessible.description: !actionAvailable ? descriptor?.reason || "Недоступно" : applied ? "Применено" : draft ? "Предпросмотр" : "Выбрать предварительно"
                        onClicked: layoutController.preview(modelData.id)
                        Keys.onUpPressed: event => { win.focusLayout(index, -1); event.accepted = true }
                        Keys.onDownPressed: event => { win.focusLayout(index, 1); event.accepted = true }
                        Keys.onLeftPressed: event => { win.focusLayout(index, -1); event.accepted = true }
                        Keys.onRightPressed: event => { win.focusLayout(index, 1); event.accepted = true }
                        contentItem: Item {
                            Rectangle {
                                x: 11; y: 11; width: 54; height: 34; radius: 10; bottomRightRadius: 3
                                color: win.paper
                                visible: preset.modelData.ratio > 0
                                Rectangle {
                                    x: 2; y: 2; width: Math.round((parent.width - 4) * preset.modelData.ratio)
                                    height: parent.height - 4; radius: 8; bottomRightRadius: 2
                                    color: preset.applied || preset.draft ? win.brandFill : win.seam
                                }
                                Rectangle {
                                    visible: preset.modelData.ratio < 1
                                    x: 5 + Math.round((parent.width - 4) * preset.modelData.ratio)
                                    y: 2; height: parent.height - 4
                                    width: Math.max(0, parent.width - x - 2); radius: 6; bottomRightRadius: 2
                                    color: win.edge
                                }
                            }
                            Label {
                                x: 75; y: preset.applied || preset.draft || !preset.actionAvailable ? 8 : 19
                                width: Math.max(0, parent.width - x - 9)
                                text: preset.text; color: preset.foreground; font.weight: Font.DemiBold; elide: Text.ElideRight
                            }
                            Glyph {
                                x: 26; y: 16; width: 24; height: 24; sign: "return"
                                tint: preset.foreground; visible: preset.modelData.id === "restore"
                            }
                            Label {
                                x: 75; y: 31; width: Math.max(0, parent.width - 84)
                                text: !preset.actionAvailable ? preset.descriptor?.reason || "Недоступно" : preset.applied ? "Применено" : preset.draft ? "Предпросмотр" : ""
                                font.pixelSize: 12; color: preset.selected ? preset.foreground : win.muted; elide: Text.ElideRight
                            }
                        }
                    }
                }
                ActionPair {
                    id: layoutActions
                    firstText: "Применить"
                    firstEnabled: !layoutController.busy && !!layoutController.selected && layoutController.selected !== layoutController.applied
                    onFirstClicked: layoutController.apply()
                    secondText: layoutController.selected && layoutController.selected !== layoutController.applied ? "Отмена" : "Назад"
                    onSecondClicked: win.back()
                }
            }
        }
        Flickable {
            id: powerPage
            visible: win.page === "power" && win.revealBody(43)
            x: win.contentInset; y: win.contentTop; width: panel.width - x * 2
            height: win.openingContent ? Math.min(win.bodyViewport, 43) : win.bodyViewport
            contentWidth: width
            readonly property real confirmHeight: Math.max(73, powerConfirm.y + powerConfirm.implicitHeight)
            contentHeight: win.powerChoice ? confirmHeight : powerOptions.implicitHeight
            clip: true; boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar { policy: win.interactive ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff }
            Column {
                id: powerOptions
                visible: !win.powerChoice
                width: powerPage.width; spacing: 7
                PowerOption { id: powerFirst; powerAction: "suspend"; glyph: "suspend"; text: "Сон" }
                PowerOption { powerAction: "restart"; glyph: "restart"; text: "Перезагрузка" }
                PowerOption { powerAction: "off"; glyph: "power"; text: "Выключение" }
                PowerOption { powerAction: "signout"; glyph: "signout"; text: "Выход из сеанса" }
                Label {
                    width: parent.width; wrapMode: Text.WordWrap
                    // Reserve the label's space while the viewport is still expanding.
                    opacity: y >= powerPage.contentY && y + height <= powerPage.contentY + powerPage.height ? 1 : 0
                    text: desktop.simulatesPower ? "Симуляция системных действий" : "Выберите действие для подтверждения"; color: win.muted
                }
            }
            Column {
                id: powerConfirm
                visible: !!win.powerChoice
                x: powerPage.width >= 325 ? 76 : 0
                y: x ? 0 : 80
                width: powerPage.width - x; spacing: 11
                onVisibleChanged: if (visible && win.interactive) Qt.callLater(() => {
                    if (visible && win.interactive) powerActions.focusFirst()
                })
                Label {
                    text: win.powerAccepted ? (desktop.simulatesPower ? "Действие подтверждено в симуляции" : "Действие принято системой")
                        : (desktop.simulatesPower ? "Подтвердить действие в симуляции?" : "Подтвердить системное действие?")
                    font.pixelSize: 17; wrapMode: Text.Wrap; width: parent.width
                }
                ActionPair {
                    id: powerActions
                    primaryLast: true
                    firstText: win.powerAccepted ? "Закрыть" : "Назад"
                    onFirstClicked: win.back()
                    secondVisible: !win.powerAccepted
                    secondText: "Подтвердить"
                    onSecondClicked: desktop.commitPower(win.powerChoice)
                }
            }
        }
        Item {
            id: powerTransfer
            y: powerPage.y
            width: parent.width; height: powerPage.height
            visible: powerPage.visible && !!win.powerOrigin && (!!win.powerChoice || win.powerProgress > 0)
            clip: true
            readonly property real progress: win.powerProgress
            readonly property real badgeStart: .45
            readonly property real sourceY: win.powerOrigin
                ? win.powerOrigin.y + win.powerOrigin.height / 2 - powerPage.contentY : 0
            // Confirmation has a dedicated icon column. When the list returns, land
            // inside the original row immediately, never over a neighbour's label or focus ring.
            readonly property real targetY: 40 - powerPage.contentY
            readonly property real sourceX: powerPage.x + 24
            readonly property real targetX: powerPage.x + 25
            readonly property real centerX: win.pixel(win.mix(sourceX, targetX, progress))
            readonly property real centerY: win.powerChoice
                ? win.pixel(Math.min(height - 14, win.mix(sourceY, targetY, progress)))
                : win.pixel(sourceY)
            FormaBloom {
                id: powerBadge
                // Grow a solid badge so the glyph takes its matching ink in the same frame.
                visible: !!win.powerChoice && powerTransfer.progress >= powerTransfer.badgeStart
                readonly property real growth: (powerTransfer.progress - powerTransfer.badgeStart)
                    / (1 - powerTransfer.badgeStart)
                x: powerTransfer.centerX - width / 2
                y: powerTransfer.centerY - height / 2
                width: win.mix(34, 64, Math.max(0, growth))
                height: width
                phase: Math.max(0,growth)
                fill: win.accent
            }
            Glyph {
                x: powerTransfer.centerX - width / 2
                y: powerTransfer.centerY - height / 2
                width: win.mix(20, 23, powerTransfer.progress); height: width
                sign: win.powerOrigin?.glyph || ""
                tint: powerBadge.visible ? win.accentInk : win.ink
            }
        }
        Label {
            visible: !!text && win.interactive
            x: win.contentInset; y: panel.height - 24; width: panel.width - x * 2
            text: win.footerText
            color: win.muted; font.pixelSize: 11; elide: Text.ElideRight
        }
    }
}
