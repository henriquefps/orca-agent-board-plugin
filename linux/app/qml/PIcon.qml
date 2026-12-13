import QtQuick
import QtQuick.Shapes
import "Phosphor.js" as P

// A Phosphor icon (the Mac app's outlines), `size` at 100% (it follows the zoom), filled with `color`. `spinning` turns
// it (the running status); `slashed` strikes it through (Hide children), with `slashGap` the colour behind it.
Item {
    id: root
    property string name
    property real size: 16
    property color color: Theme.mutedForeground
    property bool spinning: false
    property bool slashed: false
    property color slashGap: Theme.background
    property bool fixedSize: false
    readonly property real px: fixedSize ? size : Math.round(size * Theme.zoom)
    // A delegate reused from working to unread keeps no angle.
    onSpinningChanged: if (!spinning) shape.rotation = 0
    implicitWidth: px
    implicitHeight: px

    Shape {
        id: shape
        width: root.px
        height: root.px
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            fillColor: root.color
            strokeColor: "transparent"
            strokeWidth: 0
            fillRule: ShapePath.WindingFill
            scale: Qt.size(root.px / 256, root.px / 256)
            PathSvg { path: P.paths[root.name] || "" }
        }
        RotationAnimator on rotation {
            running: root.spinning && root.visible
            from: 0
            to: 360
            duration: 1100
            loops: Animation.Infinite
        }
    }
    Shape {
        visible: root.slashed
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: root.slashGap
            strokeWidth: 4 * root.px / 14
            capStyle: ShapePath.RoundCap
            fillColor: "transparent"
            startX: root.px * 0.12; startY: root.px * 0.12
            PathLine { x: root.px * 0.88; y: root.px * 0.88 }
        }
        ShapePath {
            strokeColor: root.color
            strokeWidth: 1.5 * root.px / 14
            capStyle: ShapePath.RoundCap
            fillColor: "transparent"
            startX: root.px * 0.12; startY: root.px * 0.12
            PathLine { x: root.px * 0.88; y: root.px * 0.88 }
        }
    }
}
