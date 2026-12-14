import QtQuick
import QtQuick.Shapes

Shape {
    id: icon
    property string sign: "workspace"
    property color tint: "#20372e"
    // Every icon uses the same 24-unit artboard. The X is drawn around its actual center.
    readonly property bool usesSvgViewport: sign !== "close"
    readonly property real pathScale: usesSvgViewport && width > 0 && height > 0 ? Math.min(width, height) / 24 : 1
    readonly property string geometry: {
        switch (sign) {
        case "capture": return "M 9 4 H 4 V 9 M 15 4 H 20 V 9 M 4 15 V 20 H 9 M 13 16 H 21 M 17 12 V 20"
        case "lock": return "M 7 10 V 7 A 5 5 0 0 1 17 7 V 10 M 5 10 H 19 V 21 H 5 Z M 12 14 V 17"
        case "system": return "M 9 4 L 10 2 H 14 L 15 4 L 18 6 L 20 6 L 22 10 L 20 12 L 22 15 L 20 18 H 17 L 15 20 L 14 22 H 10 L 9 20 L 6 18 H 4 L 2 15 L 4 12 L 2 9 L 4 6 H 6 Z M 16 12 A 4 4 0 1 0 8 12 A 4 4 0 1 0 16 12"
        case "shuffle": return "M 3 6 H 5 Q 8 6 13 15 Q 15 18 17 18 H 21 M 18 15 L 21 18 L 18 21 M 3 18 H 5 Q 7 18 9 15 M 14 9 Q 16 6 18 6 H 21 M 18 3 L 21 6 L 18 9"
        case "clear": return "M 4 6 H 20 M 8 6 V 3 H 16 V 6 M 6 7 L 7 21 H 17 L 18 7 M 10 10 V 17 M 14 10 V 17"
        case "forma": return "M 12 3 Q 13 10 21 12 Q 13 14 12 21 Q 10 14 3 12 Q 10 10 12 3"
        case "palette": return "M 20 12 Q 20 15 17 15 H 15 Q 12 15 14 18 Q 15 21 11 21 A 9 9 0 1 1 20 12 Z M 7 12 V 12.5 M 10 8 V 8.5 M 15 8 V 8.5"
        case "calendar": return "M 7 3 V 7 M 17 3 V 7 M 4 10 H 20 M 6 5 H 18 Q 20 5 20 7 V 18 Q 20 20 18 20 H 6 Q 4 20 4 18 V 7 Q 4 5 6 5 M 8 15 H 11"
        case "check": return "M 4 12 L 10 18 L 20 6"
        case "previous": return "M 15 6 L 9 12 L 15 18"
        case "next": return "M 9 6 L 15 12 L 9 18"
        case "bell": return "M 18 10 A 6 6 0 0 0 6 10 V 15 L 4 17 H 20 L 18 15 Z M 10 20 Q 12 22 14 20"
        case "muted": return "M 4 10 H 8 L 13 6 V 18 L 8 14 H 4 Z M 16 10 L 20 14 M 20 10 L 16 14"
        case "mic-off": return "M 9 10 V 6 Q 9 3 12 3 Q 15 3 15 6 V 10 M 7 11 V 12 Q 7 17 12 17 Q 15 17 17 14 M 12 17 V 21 M 9 21 H 15 M 4 4 L 20 20"
        case "mic": return "M 9 10 V 6 Q 9 3 12 3 Q 15 3 15 6 V 10 Q 15 13 12 13 Q 9 13 9 10 M 7 11 V 12 Q 7 17 12 17 Q 17 17 17 12 V 11 M 12 17 V 21 M 9 21 H 15"
        case "bluetooth": return "M 12 3 V 21 L 17 16 L 7 7 M 7 17 L 17 8 L 12 3"
        case "coffee": return "M 5 5 H 16 V 11 Q 16 15 12 15 H 9 Q 5 15 5 11 Z M 16 6 H 18 Q 22 6 20 10 Q 19 11 16 11 M 4 19 H 20"
        case "night": return "M 17 16 A 7 7 0 1 1 8 7 A 6 6 0 0 0 17 16 M 16 4 V 10 M 13 7 H 19"
        case "volume": return "M 4 10 H 8 L 13 6 V 18 L 8 14 H 4 Z M 16 9 Q 19 12 16 15 M 19 7 Q 23 12 19 17"
        case "wifi": return "M 3 8 Q 12 1 21 8 M 6 11 Q 12 6 18 11 M 9 14 Q 12 11 15 14 M 12 18 V 18.6"
        case "ethernet": return "M 5 5 H 19 V 16 H 5 Z M 9 16 V 20 H 15 V 16 M 8 8 V 11 M 12 8 V 11 M 16 8 V 11"
        case "offline": return "M 3 8 Q 12 1 21 8 M 6 11 Q 12 6 18 11 M 4 5 L 20 20"
        case "play": return "M 8 5 L 19 12 L 8 19 Z"
        case "pause": return "M 9 6 V 18 M 15 6 V 18"
        case "close": {
            const cx = width / 2, cy = height / 2, arm = Math.min(width, height) / 3
            return `M ${cx-arm} ${cy-arm} L ${cx+arm} ${cy+arm} M ${cx+arm} ${cy-arm} L ${cx-arm} ${cy+arm}`
        }
        case "return": return "M 9 5 L 4 10 L 9 15 M 4 10 H 13 Q 19 10 19 16 V 19"
        case "search": return "M 14.8 14.8 L 20 20 M 16.5 10.2 A 6.3 6.3 0 1 1 3.9 10.2 A 6.3 6.3 0 1 1 16.5 10.2"
        case "layout": return "M 4 5 H 20 V 19 H 4 Z M 13.7 5 V 19"
        case "clock": return "M 20 12 A 8 8 0 1 1 4 12 A 8 8 0 1 1 20 12 M 12 7 V 12 L 15 14"
        case "suspend": return "M 17 16 A 7 7 0 1 1 8 7 A 6 6 0 0 0 17 16 M 16 4 V 10 M 13 7 H 19"
        case "restart": return "M 19 10 A 7.3 7.3 0 1 0 18 17 M 19 4 V 10 H 13"
        case "signout": return "M 10 5 H 5 V 19 H 10 M 9 12 H 20 M 16 8 L 20 12 L 16 16"
        case "power": return "M 12 3 V 11 M 8 6 A 7.5 7.5 0 1 0 16 6"
        case "arrow": return "M 4 12 H 19 M 13 6 L 19 12 L 13 18"
        case "overview": return "M 4 4 H 10 V 10 H 4 Z M 14 4 H 20 V 10 H 14 Z M 4 14 H 10 V 20 H 4 Z M 14 14 H 20 V 20 H 14 Z"
        case "controls": return "M 4 7 H 8 M 12 7 H 20 M 8 4 V 10 M 4 17 H 13 M 17 17 H 20 M 17 14 V 20"
        case "window": return "M 4 5 H 20 V 19 H 4 Z M 4 9 H 20"
        default: return "M 4 5 H 20 V 19 H 4 Z M 4 9 H 20 M 10 9 V 19"
        }
    }
    preferredRendererType: Shape.CurveRenderer
    // Scale the SVG viewport instead of fitting the path's occupied bounds.
    transformOrigin: Item.TopLeft
    scale: pathScale
    fillMode: Shape.NoResize
    horizontalAlignment: Shape.AlignLeft
    verticalAlignment: Shape.AlignTop
    ShapePath {
        strokeColor: icon.tint
        strokeWidth: 1.65 / icon.pathScale
        capStyle: ShapePath.RoundCap
        joinStyle: ShapePath.RoundJoin
        fillColor: "transparent"
        PathSvg { path: icon.geometry }
    }
}
