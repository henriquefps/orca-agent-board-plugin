import QtQuick
import AgentBoard.Native

// List, Projects, Tree, Runs.
Rectangle {
    id: seg
    property var views: []
    property string current
    radius: 9
    color: Theme.muted
    implicitWidth: row.implicitWidth + Theme.s(4)
    implicitHeight: Theme.s(Theme.controlHeight)
    Row {
        id: row
        anchors.centerIn: parent
        height: parent.height - Theme.s(4)
        spacing: Theme.s(2)
        Repeater {
            model: seg.views
            delegate: Item {
                id: tab
                required property var modelData
                readonly property bool selected: modelData.id === seg.current
                width: label.implicitWidth + Theme.s(22)
                height: row.height
                Rectangle {
                    anchors.fill: parent
                    visible: tab.selected
                    radius: 7
                    color: Theme.card
                    border.color: Theme.border
                    border.width: 1
                }
                Text {
                    id: label
                    anchors.centerIn: parent
                    text: tab.modelData.title
                    font.family: Theme.family; font.pixelSize: Theme.fs(13)
                    font.weight: tab.selected ? Font.Medium : Font.Normal
                    color: tab.selected || area.containsMouse ? Theme.foreground : Theme.mutedForeground
                }
                MouseArea {
                    id: area
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: Board.send("board.setView", {view: tab.modelData.id})
                }
                Accessible.role: Accessible.PageTab
                Accessible.name: modelData.title
            }
        }
    }
}
