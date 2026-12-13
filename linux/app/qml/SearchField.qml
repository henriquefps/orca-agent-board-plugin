import QtQuick
import QtQuick.Controls as QQC2
import AgentBoard.Native

// The board's search: sends `board.search` as you type; the engine filters.
Rectangle {
    id: f
    property alias text: input.text
    property alias placeholder: hint.text
    signal leave()
    function focusField() { input.forceActiveFocus(); input.selectAll() }
    readonly property bool focused: input.activeFocus
    radius: Theme.radiusControl
    color: Theme.card
    border.width: 1
    border.color: input.activeFocus ? Qt.alpha(Theme.primary, 0.6) : Theme.input
    implicitHeight: Math.max(input.implicitHeight, Theme.s(16)) + Theme.s(16)

    PIcon {
        id: glass
        name: "magnifying-glass"
        size: 16
        anchors.left: parent.left; anchors.leftMargin: Theme.s(12)
        anchors.verticalCenter: parent.verticalCenter
    }
    TextInput {
        id: input
        anchors.left: glass.right; anchors.leftMargin: Theme.s(8)
        anchors.right: clear.visible ? clear.left : parent.right; anchors.rightMargin: Theme.s(8)
        anchors.verticalCenter: parent.verticalCenter
        font.family: Theme.family; font.pixelSize: Theme.fs(13)
        color: Theme.foreground
        selectionColor: Theme.unread
        selectedTextColor: "white"
        clip: true
        onTextEdited: Board.send("board.search", {text: text})
        Keys.onEscapePressed: (e) => {
            if (text.length > 0) { text = ""; Board.send("board.search", {text: ""}) } else { f.leave() }
        }
        Keys.onDownPressed: f.leave()
        Text {
            id: hint
            anchors.fill: parent
            verticalAlignment: Text.AlignVCenter
            visible: input.text.length === 0
            font: input.font
            color: Theme.mutedForeground
            elide: Text.ElideRight
        }
    }
    PIcon {
        id: clear
        visible: input.text.length > 0
        name: "x-circle"
        size: 16
        anchors.right: parent.right; anchors.rightMargin: Theme.s(12)
        anchors.verticalCenter: parent.verticalCenter
        MouseArea {
            anchors.fill: parent
            anchors.margins: -4
            cursorShape: Qt.PointingHandCursor
            onClicked: { input.text = ""; Board.send("board.search", {text: ""}) }
        }
    }
}
