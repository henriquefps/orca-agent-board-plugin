import QtQuick
import QtQuick.Effects

// A bot's picture: the image Orca serves, its emoji, or its initial in a tinted circle. `size` at 100%.
Item {
    id: a
    property var avatar: ({})
    property real size: 24
    readonly property real px: Math.round(size * Theme.zoom)
    implicitWidth: px
    implicitHeight: px
    Rectangle {
        anchors.fill: parent
        radius: width / 2
        visible: a.avatar.kind !== "image"
        color: a.avatar.kind === "initial" ? Qt.alpha(Theme.avatarTint(a.avatar.color), 0.18) : Theme.muted
        Text {
            anchors.centerIn: parent
            text: a.avatar.text || ""
            font.family: Theme.family
            font.pixelSize: Math.max(12, Math.round(a.size * (a.avatar.kind === "emoji" ? 0.62 : 0.55) * Theme.zoom))
            font.weight: Font.DemiBold
            color: a.avatar.kind === "initial" ? Theme.avatarTint(a.avatar.color) : Theme.foreground
        }
    }
    Image {
        id: img
        anchors.fill: parent
        visible: false
        source: a.avatar.kind === "image" ? "file://" + a.avatar.path : ""
        sourceSize: Qt.size(a.px * 2, a.px * 2)
        smooth: true
        mipmap: true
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
        visible: a.avatar.kind === "image"
        source: img
        maskEnabled: true
        maskSource: mask
    }
}
