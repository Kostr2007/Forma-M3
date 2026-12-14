import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window

Window {
    id: bar
    title: "Forma · Панель i3"
    objectName: "formaDock"
    visible: false
    flags: Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus
    x: Screen.virtualX
    y: Screen.virtualY
    width: Screen.width
    height: 60
    color: "transparent"
    Rectangle {
        anchors.fill: parent
        color: bar.translucent ? "transparent" : bar.night
    }

    property color cool: accent
    property color coolInk: accentInk
    property color alternate: surface
    property color alternateInk: ink
    property color night: "#162a23"
    property color panelPaper: surface
    property color surface: "#243b31"
    property color ink: "#e8f4e7"
    property color quiet: "#c2d7c6"
    property color accent: "#d2f3ab"
    property color accentInk: "#20381a"
    property color edge: "#405a48"
    property color brand: bar.accent
    property color brandInk: bar.accentInk
    property bool translucent: true
    property bool reduceMotion: false
    property string openView: ""
    property string absorbedSource: ""
    property bool materialEnabled: false
    property bool legacyPopup: false
    readonly property var cfg: barState.data.config || ({})
    readonly property var sound: barState.data.audio || ({})
    readonly property var network: barState.data.network || ({})
    readonly property var media: barState.data.media || ({})
    readonly property var notifications: barState.data.notifications || ({})
    readonly property var client: bridge.windowRows.find(item => item.id === bridge.activeWindowId)
    readonly property int deskCount: Math.max(cfg.workspaces || 5,
        ...bridge.workspaceRows.map(row => row.number > 0 && row.number <= 10 ? row.number : 0))
    readonly property int iconWidth: 40
    readonly property int deskWidth: compactDock && width < 398 ? 26 : 34
    readonly property int compactOverviewWidth: 42
    readonly property int compactClockWidth: 66
    readonly property int compactInset: 4
    readonly property int compactGap: 2
    readonly property bool compactDock: width < 620
    readonly property bool centerClock: width >= 700 || (compactDock && width >= 365)
    readonly property bool clockShowsDate: cfg.date !== false && width >= 1220
    readonly property int clockWidth: compactDock ? compactClockWidth : clockShowsDate ? 174 : 73
    readonly property bool keyboardAvailable: cfg.show_kbd !== false && !!barState.data.keyboard
        && (!compactDock || width >= 409)
    readonly property bool mediaAvailable: cfg.show_media !== false && !!media.active
    readonly property bool volumeAvailable: cfg.show_volume !== false
    readonly property int compactDeskCount: Math.min(2, deskCount)
    // Reserve fixed hit rectangles and group gaps before fitting optional status keys.
    readonly property int compactFixedWidth: 2 * compactInset + 7 * compactGap
        + 4 * iconWidth + compactOverviewWidth + compactClockWidth
        + compactDeskCount * deskWidth + (compactDeskCount - 1) * compactGap
        + (keyboardAvailable ? iconWidth + compactGap : 0)
    readonly property int endCapacity: Math.floor(((width - clockWidth) / 2 - compactInset) / (iconWidth + compactGap))
    readonly property var compactExtras: [
        "network", volumeAvailable ? "volume" : "", "notifications",
        mediaAvailable ? "media" : "", sound.micmuted || absorbedSource === "microphone" ? "microphone" : ""
    ].filter(Boolean).slice(0, Math.max(0, Math.floor((width - compactFixedWidth) / (iconWidth + compactGap))))

    signal requested(string view, real screenX, real screenY, rect screenBounds, var source)
    signal legacyRequested()
    signal rejected()

    function launch() {
        if (!bridge.prepareDock(bar)) {
            rejected()
            return
        }
        visible = true
    }
    function openFrom(view, item) {
        if (!bridge.componentEnabled(view) || !item) return
        if (legacyPopup) { barState.action("close-popups"); legacyPopup = false }
        const tip = item.mapToGlobal(item.width / 2, item.height - 4)
        requested(view, tip.x, tip.y, Qt.rect(Screen.virtualX, Screen.virtualY, Screen.width, Screen.height),
            materialEnabled && item.materialRole ? item : null)
    }
    function openPage(view) {
        const targets = {workspaces: taskKey, overview: taskKey, shelf: launcherKey,
            controls: controlKey, quickSettings: controlKey, layouts: controlKey, calendar: clockKey, power: powerKey,
            network: networkKey.visible ? networkKey : controlKey, sound: volumeKey.visible ? volumeKey : controlKey,
            notifications: noticeKey.visible ? noticeKey : controlKey}
        openFrom(view, targets[view])
    }
    function legacy(action) {
        legacyRequested()
        if (barState.action(action)) legacyPopup = true
    }
    readonly property rect launcherCap: Qt.rect(bar.x + dockLayout.anchors.leftMargin,
        bar.y + Math.round((bar.height-launcherKey.height)/2), launcherKey.width, launcherKey.height)
    // With XRender damage tracking, even a clock tick can repaint the dock's
    // transparent bottom margin across Rofi. Stop drawing at the actual join.
    // Keep the dock geometry and its i3 strut unchanged.
    function syncLauncherClip() {
        if (!visible) return
        const bottom = launcherKey.joined ? Math.round((height + launcherKey.height) / 2) - 1 : height
        bridge.setOverlayPaintRegion(bar, [Qt.rect(0, 0, width, bottom)])
    }
    onWidthChanged: syncLauncherClip()
    function openLauncher(keyboard) {
        legacyRequested()
        if (legacyPopup) { barState.action("close-popups"); legacyPopup = false }
        if (!barState.launcher(!!keyboard, bar.reduceMotion, Math.round(launcherCap.x - Screen.virtualX), -1, String(bar.panelPaper), bar.materialEnabled, Math.round(launcherCap.width)))
            openFrom("shelf", launcherKey)
    }
    function fitsExtra(name) {
        if (!compactDock) return true
        if (!compactExtras.includes(name)) return false
        if (name === "media") return true
        return compactExtras.filter(id => id !== "media").indexOf(name) < endCapacity - 2 - Number(keyboardAvailable)
    }

    component Key: Button {
        id: key
        property string sign: ""
        property string shown: text
        property bool highlight: false
        property bool muted: false
        property bool compact: false
        property bool urgent: false
        property bool tonal: false
        property string materialRole: ""
        property bool materialAccent: false
        property bool joined: false
        property bool pressGlyph: false
        property bool innerLeft: false
        property bool innerRight: false
        property bool rollLayout: false
        property int labelWeight: highlight || compact ? Font.Bold : Font.Normal
        readonly property bool clock: materialRole === "clock"
        readonly property bool mediaKeyFace: pressGlyph
        readonly property bool family: materialRole === "controls" || clock
        FormaSpring {
            id: touch; instant: bar.reduceMotion; k: 305; damping: 19; tolerance: .004
            target: key.joined || key.absorbed ? 0 : key.down ? -.45 : key.hovered ? 1 : 0
        }
        readonly property color foreground: joined || absorbed ? bar.ink : materialAccent ? bar.brandInk
            : family ? bar.accentInk : mediaKeyFace ? bar.coolInk : materialRole === "power" ? bar.alternateInk : highlight || urgent ? bar.accentInk : muted ? bar.quiet : bar.ink
        readonly property color materialFill: materialAccent
            ? bar.brand
            : family ? bar.accent : mediaKeyFace ? bar.cool : materialRole === "power" ? bar.alternate : bar.surface
        readonly property real materialRadius: compact || materialAccent || materialRole === "power" ? 19 : 16
        // The dock and the overlay present on separate X11 windows. Keep the
        // same ink and fill under the cap, even when the dock presents first.
        readonly property bool absorbed: materialRole !== "" && materialRole === bar.absorbedSource
        height: 38
        implicitHeight: 38
        Layout.preferredHeight: 38
        padding: 0
        hoverEnabled: true
        focusPolicy: Qt.NoFocus
        Accessible.name: key.text
        background: Rectangle {
            radius: Math.min(19,key.materialRadius - (key.joined || key.absorbed ? 0 : 9*touch.value))
            topLeftRadius: key.innerLeft && !key.absorbed ? 6 : radius
            topRightRadius: key.innerRight && !key.absorbed ? 6 : radius
            bottomLeftRadius: key.joined ? 0 : topLeftRadius
            bottomRightRadius: key.joined ? 0 : key.materialAccent && !key.absorbed ? 5 : topRightRadius
            color: key.joined || key.absorbed ? bar.panelPaper : key.urgent ? "#ffd19c" : key.highlight ? bar.accent
                : key.materialFill
            Rectangle {
                anchors.fill: parent
                radius: parent.radius
                topLeftRadius: parent.topLeftRadius; topRightRadius: parent.topRightRadius
                bottomLeftRadius: parent.bottomLeftRadius; bottomRightRadius: parent.bottomRightRadius
                color: key.foreground
                opacity: key.joined || key.absorbed ? 0 : key.down ? .16 : key.hovered ? .08 : 0
                Behavior on opacity { enabled: !bar.reduceMotion; NumberAnimation { duration: key.down ? 45 : 105; easing.type: Easing.OutCubic } }
            }
        }
        contentItem: FormaDockFace {
            impulse: bar.reduceMotion || key.joined || key.absorbed ? 0 : touch.value
            sign: key.sign
            shown: key.shown
            ink: key.foreground
            base: key.joined || key.absorbed ? bar.panelPaper : key.materialFill
            labelSize: key.compact ? 12 : 13
            labelWeight: key.labelWeight
            pressDepth: key.pressGlyph && key.down && !bar.reduceMotion ? 1 : 0
            animatedTransport: key.pressGlyph && !bar.reduceMotion
            animatedLayout: key.rollLayout && !bar.reduceMotion && ["EN","RU"].includes(key.shown)
        }
    }

    Rectangle { height: 1; width: parent.width; anchors.bottom: parent.bottom; color: bar.edge; visible: !bar.translucent }
    RowLayout {
        id: dockLayout
        anchors.fill: parent
        anchors.leftMargin: bar.compactDock ? bar.compactInset : bar.width >= 950 ? 20 : 10
        anchors.rightMargin: anchors.leftMargin
        spacing: bar.compactDock ? bar.compactGap : bar.width >= 950 ? 12 : 4
        // Center in output coordinates, not in the gap between unequal side groups.
        // On desktop widths, give the clock priority over long media/window labels.
        readonly property real clockLeftBudget: (width - bar.clockWidth) / 2 - 2 * spacing
        readonly property real fixedStartWidth: launcherKey.Layout.preferredWidth + desks.implicitWidth
            + 2 * startKeys.spacing
        readonly property real mediaFootprint: mediaKey.visible ? mediaKey.Layout.preferredWidth + middleKeys.spacing : 0
        RowLayout {
            id: startKeys
            spacing: bar.compactDock ? bar.compactGap : 4
            Key {
                id: launcherKey
                text: "Поиск приложений"
                shown: bar.width >= 1270 ? "Forma" : ""
                labelWeight: Font.Bold
                sign: "forma"
                Layout.preferredWidth: shown ? 82 : bar.iconWidth
                tonal: true
                materialRole: "shelf"
                joined: barState.launcherAttached && bar.materialEnabled
                onJoinedChanged: bar.syncLauncherClip()
                materialAccent: bar.materialEnabled
                highlight: !bar.materialEnabled && bar.openView === "shelf"
                onClicked: bar.openLauncher(false)
                TapHandler { acceptedButtons: Qt.RightButton; onTapped: barState.action("appearance") }
            }
            Item {
                id: desks
                Layout.alignment: Qt.AlignVCenter
                implicitWidth: count * pitch - bar.compactGap
                implicitHeight: 38
                readonly property int count: Math.min(bar.width >= 1350 ? 10 : bar.width >= 800 ? 5 :
                    bar.width >= 680 ? 4 : bar.compactDeskCount, bar.deskCount)
                readonly property int pitch: bar.deskWidth + bar.compactGap
                readonly property int selected: (bridge.workspaceRows.find(ws => ws.focused)?.number || 0) - 1
                property int offset: 0
                readonly property int active: selected - offset
                // Keep the focused workspace in a compact strip. Shift only when
                // crossing its edges, so a click never moves the key under the pointer.
                function fitSelection() {
                    let start = Math.min(offset, Math.max(0, bar.deskCount - count))
                    if (selected >= 0 && selected < bar.deskCount) {
                        if (selected < start) start = selected
                        if (selected >= start + count) start = selected - count + 1
                    }
                    offset = start
                }
                readonly property bool represented: active >= 0 && active < count
                property bool ready: false
                // Rubber Dock. Choose the leading spring from the actual midpoint.
                // Only the paint moves. Never restart either velocity on reversal.
                FormaSpring { id: west; instant: bar.reduceMotion; tolerance: .18 }
                FormaSpring { id: east; instant: bar.reduceMotion; tolerance: .18 }
                function pointTo(snap) {
                    if (!ready) return
                    const a = active * pitch + 2, b = a + bar.deskWidth - 4
                    if (active < 0 || active >= count || snap || bar.reduceMotion || east.target <= 0) {
                        west.snap(a); east.snap(b)
                        return
                    }
                    const direction = Math.sign(a + b - west.value - east.value)
                    west.k = direction > 0 ? 150 : direction < 0 ? 640 : 600
                    west.damping = direction > 0 ? 16 : direction < 0 ? 38 : 44
                    east.k = direction > 0 ? 640 : direction < 0 ? 150 : 600
                    east.damping = direction > 0 ? 38 : direction < 0 ? 16 : 44
                    west.target = a; east.target = b
                }
                Component.onCompleted: { fitSelection(); ready = true; pointTo(true) }
                onSelectedChanged: if (ready) fitSelection()
                // Depend on the final local slot, including changes to offset.
                // selectedChanged can arrive before the active binding is evaluated.
                onActiveChanged: pointTo(false)
                onCountChanged: if (ready) { fitSelection(); pointTo(true) }
                onPitchChanged: if (ready) pointTo(true)
                Rectangle { anchors.fill: parent; radius: 19; color: bar.surface }
                Rectangle {
                    id: cursor
                    visible: desks.represented
                    readonly property real span: bar.deskWidth - 4
                    width: Math.min(desks.width - 4, Math.max(22, Math.round(Math.abs(east.value - west.value))))
                    height: Math.round(span * Math.max(.66, Math.min(1.08, Math.sqrt(span / width))))
                    x: Math.max(2, Math.min(desks.width - width - 2, Math.round(Math.min(west.value, east.value))))
                    anchors.verticalCenter: parent.verticalCenter
                    radius: height / 2
                    color: bar.brand
                    // Fold the petals into the moving band. Leading and trailing springs belong to
                    // the band only; the foreground numbers never move or rotate.
                    FormaBloom {
                        anchors.centerIn: parent
                        width: parent.height + 5; height: width
                        fill: bar.brand
                        reach: Math.max(0, 1 - Math.abs(cursor.width - cursor.span) / 14)
                        twist: bar.reduceMotion ? 0 : (cursor.x - west.target) * 2.4
                    }
                }
                Repeater {
                    model: desks.count
                    Button {
                        id: deskKey
                        required property int index
                        readonly property int number: desks.offset + index + 1
                        readonly property var space: bridge.workspaceRows.find(item => item.number === number)
                        x: index * desks.pitch; width: bar.deskWidth; height: desks.height
                        padding: 0; hoverEnabled: true; focusPolicy: Qt.NoFocus
                        Accessible.name: space?.name || "Рабочий стол " + number
                        Accessible.selected: desks.active === index
                        onClicked: { bar.legacyRequested(); bridge.activateWorkspaceNumber(number) }
                        background: Rectangle {
                            radius: 17
                            color: Qt.alpha(bar.ink, deskKey.down ? .16 : deskKey.hovered ? .08 : 0)
                        }
                        contentItem: Item {
                            Text {
                                id: digit
                                anchors.centerIn: parent; text: deskKey.number
                                font.pixelSize: 13; font.weight: Font.DemiBold
                                color: deskKey.space ? bar.ink : bar.quiet
                            }
                            // Second ink layer covers only the part crossing the moving fill.
                            Item {
                                readonly property real start: cursor.x - deskKey.x
                                x: Math.max(0, start)
                                width: Math.max(0, Math.min(deskKey.width, start + cursor.width) - x)
                                height: parent.height; clip: true; visible: cursor.visible && width > 0
                                Text {
                                    x: digit.x - parent.x; y: digit.y
                                    text: digit.text; font: digit.font; color: bar.brandInk
                                }
                            }
                            Rectangle {
                                visible: !!deskKey.space && desks.active !== deskKey.index
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: 30; width: deskKey.space?.urgent ? 10 : 4; height: 3
                                radius: 1.5; color: bar.brand
                            }
                        }
                    }
                }
                WheelHandler {
                    target: null
                    onWheel: event => {
                        const number = bridge.workspaceRows.find(row => row.focused)?.number || 1
                        const next = Math.max(1, Math.min(bar.deskCount, number + (event.angleDelta.y > 0 ? -1 : 1)))
                        if (next !== number) { bar.legacyRequested(); bridge.activateWorkspaceNumber(next) }
                        event.accepted = true
                    }
                }
            }
            Key {
                id: taskKey
                Layout.preferredWidth: bar.cfg.show_title !== false && bar.width >= 700
                    ? Math.max(bar.compactOverviewWidth, Math.min(290, Math.max(75, bar.width - 805),
                        bar.centerClock ? dockLayout.clockLeftBudget - dockLayout.fixedStartWidth
                            - dockLayout.mediaFootprint : 290))
                    : bar.compactOverviewWidth
                text: bar.client?.title || "Пространства"
                shown: Layout.preferredWidth < 78 ? "" : bar.client?.title
                    || (Layout.preferredWidth >= 132 ? "Пространства" : "Обзор")
                sign: "window"
                materialRole: "overview"
                materialAccent: bar.openView === "overview" || bar.absorbedSource === "overview"
                highlight: bar.openView === "overview"
                onClicked: bar.openFrom(bridge.componentEnabled("overview") ? "overview" : "workspaces", this)
            }
        }
        Item {
            Layout.fillWidth: !bar.centerClock
            Layout.preferredWidth: bar.centerClock ? Math.max(0, Math.round(dockLayout.clockLeftBudget
                - startKeys.implicitWidth - dockLayout.mediaFootprint)) : 0
        }
        RowLayout {
            id: middleKeys
            spacing: bar.compactDock ? bar.compactGap : 4
            Key {
                id: mediaKey
                pressGlyph: true
                visible: bar.mediaAvailable && bar.fitsExtra("media")
                text: (bar.media.playing ? "Пауза" : "Воспроизвести") + " · " + (bar.media.title || "")
                shown: Layout.preferredWidth > 40 ? bar.media.title || "" : ""
                sign: bar.media.playing ? "pause" : "play"
                Layout.preferredWidth: bar.width >= 980
                    ? Math.max(bar.iconWidth, Math.min(197, bar.width - 870, Math.ceil(mediaMetrics.advanceWidth) + 46,
                        bar.centerClock ? dockLayout.clockLeftBudget - dockLayout.fixedStartWidth
                            - bar.compactOverviewWidth - middleKeys.spacing : 197))
                    : bar.iconWidth
                onClicked: barState.action("play-pause")
                TapHandler { acceptedButtons: Qt.RightButton; onTapped: bar.openFrom("sound", volumeKey.visible ? volumeKey : mediaKey) }
                WheelHandler {
                    target: null
                    onWheel: event => { barState.action(event.angleDelta.y > 0 ? "previous" : "next"); event.accepted = true }
                }
            }
            TextMetrics {
                id: mediaMetrics
                font.pixelSize: 13
                text: bar.media.title || ""
            }
            Key {
                id: clockKey
                text: "Открыть календарь"
                sign: bar.clockShowsDate ? "clock" : ""
                shown: (barState.time || "") + (bar.clockShowsDate ? "   " + barState.date : "")
                Layout.preferredWidth: bar.clockWidth
                compact: true
                labelWeight: Font.DemiBold
                tonal: true
                materialRole: "clock"
                highlight: !bar.materialEnabled && bar.openView === "calendar"
                onClicked: bar.openFrom("calendar", this)
                TapHandler { acceptedButtons: Qt.RightButton; onTapped: bar.legacy("calendar") }
            }
        }
        Item { Layout.fillWidth: true; Layout.preferredWidth: 0 }
        RowLayout {
            spacing: bar.width >= 780 ? 4 : bar.compactGap
            Rectangle {
                visible: bar.width >= 950
                Layout.preferredWidth: 1; Layout.preferredHeight: 24
                color: bar.quiet; opacity: .25
            }
            Key {
                id: keyboardKey
                rollLayout: true
                visible: bar.keyboardAvailable
                text: "Переключить раскладку клавиатуры"
                shown: barState.data.keyboard || ""
                Layout.preferredWidth: bar.compactDock ? bar.iconWidth : 43
                compact: true
                // The live layout switches between two foreground/background pairs atomically.
                highlight: shown === "RU"
                onClicked: barState.action("keyboard-next")
                TapHandler { acceptedButtons: Qt.RightButton; onTapped: barState.action("input-settings") }
            }
            Key {
                id: networkKey
                innerRight: volumeKey.visible
                visible: bar.fitsExtra("network")
                text: bar.network.vpn ? "Сеть и VPN" : (bar.network.label || "Сеть")
                materialRole: "network"
                shown: bar.network.vpn && bar.width >= 930 ? "VPN" : ""
                sign: bar.network.type === "ethernet" ? "ethernet" : bar.network.type === "wifi" ? "wifi" : "offline"
                Layout.preferredWidth: shown ? 66 : bar.iconWidth
                onClicked: bar.openFrom("network", this)
            }
            Key {
                id: volumeKey
                innerLeft: networkKey.visible
                innerRight: micKey.visible
                materialRole: "sound"
                visible: bar.volumeAvailable && bar.fitsExtra("volume")
                text: bar.sound.muted ? "Звук выключен" : "Громкость"
                shown: bar.sound.muted || bar.sound.vol === undefined || bar.width < 760 ? "" : String(bar.sound.vol) + "%"
                sign: bar.sound.muted ? "muted" : "volume"
                Layout.preferredWidth: shown ? 74 : bar.iconWidth
                onClicked: bar.openFrom("sound", this)
                TapHandler { acceptedButtons: Qt.RightButton; onTapped: barState.action("sound-mixer") }
                WheelHandler {
                    target: null
                    onWheel: event => { barState.action(event.angleDelta.y > 0 ? "volume-up" : "volume-down"); event.accepted = true }
                }
            }
            Key {
                id: micKey
                innerLeft: volumeKey.visible
                // Keep the source occupied until retraction, including a live unmute.
                visible: (!!bar.sound.micmuted || absorbed) && bar.fitsExtra("microphone")
                text: bar.sound.micmuted ? "Микрофон выключен" : "Микрофон включён"
                materialRole: "microphone"
                shown: ""
                sign: bar.sound.micmuted ? "mic-off" : "mic"
                Layout.preferredWidth: bar.iconWidth
                onClicked: bar.openFrom("sound", this)
            }
            Key {
                id: noticeKey
                Rectangle {
                    visible: !!bar.notifications.count && !bar.notifications.paused && !noticeKey.absorbed
                    x: parent.width - 15; y: 6; width: 9; height: 9; radius: 5
                    color: bar.brand; border.width: 1.4; border.color: bar.surface
                    z: 2
                }
                innerRight: true
                materialRole: "notifications"
                visible: bar.fitsExtra("notifications")
                text: bar.notifications.paused ? "Уведомления приостановлены" : "Уведомления"
                shown: ""
                sign: "bell"
                Layout.preferredWidth: bar.iconWidth
                highlight: !bar.notifications.paused && (bar.notifications.historyLength || bar.notifications.waitingLength) > 0
                muted: !!bar.notifications.paused
                onClicked: bar.openFrom("notifications", this)
            }
            Key {
                id: controlKey
                innerLeft: noticeKey.visible
                text: "Центр управления; правой кнопкой — настройки Forma"
                shown: ""
                sign: "controls"
                Layout.preferredWidth: bar.iconWidth
                materialRole: "controls"
                tonal: true
                highlight: bar.openView === "quickSettings" || bar.openView === "layouts"
                onClicked: bridge.componentEnabled("controls") ? bar.openFrom("controls", this) : bar.legacy("controls")
                TapHandler { acceptedButtons: Qt.RightButton; onTapped: bar.openFrom("quickSettings", controlKey) }
            }
            Key {
                id: powerKey
                materialRole: "power"
                text: "Питание"
                shown: ""
                sign: "power"
                Layout.preferredWidth: bar.iconWidth
                tonal: true
                highlight: bar.openView === "power"
                onClicked: bar.openFrom("power", this)
            }
        }
    }
}
