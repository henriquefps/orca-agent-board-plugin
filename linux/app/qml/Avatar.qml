import QtQuick
import QtQuick.Effects

// A bot's picture: the image Orca serves, its mascot on its tile, its emoji, or its initial in a tinted circle. `size` at 100%.
Item {
    id: a
    property var avatar: ({})
    property real size: 24
    readonly property bool mascot: a.avatar.kind === "mascot" && face.status !== Image.Error
    readonly property bool initial: a.avatar.kind === "initial" || (a.avatar.kind === "mascot" && !mascot)
    readonly property real px: Math.round(size * Theme.zoom)
    implicitWidth: px
    implicitHeight: px
    Rectangle {
        anchors.fill: parent
        radius: width / 2
        visible: a.avatar.kind !== "image"
        color: a.mascot ? a.avatar.tile : a.initial ? Qt.alpha(Theme.avatarTint(a.avatar.color), 0.18) : Theme.muted
        Text {
            anchors.centerIn: parent
            visible: !a.mascot
            text: a.avatar.text || ""
            font.family: Theme.family
            font.pixelSize: Math.max(12, Math.round(a.size * (a.avatar.kind === "emoji" ? 0.62 : 0.55) * Theme.zoom))
            font.weight: Font.DemiBold
            color: a.initial ? Theme.avatarTint(a.avatar.color) : Theme.foreground
        }
    }
    component Picture: Image {
        anchors.fill: parent
        sourceSize: Qt.size(a.px * 2, a.px * 2)
        smooth: true
        mipmap: true
    }
    Item {
        id: img
        anchors.fill: parent
        visible: false
        layer.enabled: a.avatar.kind === "image" || a.mascot
        Picture { source: a.avatar.kind === "image" ? "file://" + a.avatar.path : "" }
        Picture { source: a.avatar.rim ? "qrc:/mascots/" + a.avatar.mascot + "-rim.webp" : "" }
        Picture { id: face; source: a.avatar.mascot ? "qrc:/mascots/" + a.avatar.mascot + ".webp" : "" }
    }
    // The picture in a circle.
    Item {
        id: mask
        anchors.fill: parent
        visible: false
        layer.enabled: true
        Rectangle { anchors.fill: parent; radius: width / 2; color: "black" }
    }
    MultiEffect {
        anchors.fill: parent
        visible: a.avatar.kind === "image" || a.mascot
        source: img
        maskEnabled: true
        maskSource: mask
        maskThresholdMin: 0.5 // with the spread: a smooth edge
        maskSpreadAtMin: 1
    }
}
