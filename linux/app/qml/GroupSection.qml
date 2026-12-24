import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import AgentBoard.Native

// A Projects group (or the Bots group): a header that collapses it, then its workspaces (or bots). The name never
// gives way: host badges go first when narrow, then the meta, the counts last.
Item {
    id: g
    property var item: ({})
    property var kids: null
    readonly property string stop: "group:" + (item.key || "")
    readonly property bool selected: Ui.selected === stop
    readonly property bool open: !!item.open
    function activate() { Ui.selected = stop; Board.send("board.toggleGroup", {key: item.key}) }
    Component.onCompleted: Ui.register(stop, headBox)
    Component.onDestruction: Ui.unregister(stop, headBox)
    implicitHeight: col.implicitHeight + Theme.s(8)

    ColumnLayout {
        id: col
        width: parent.width
        spacing: Theme.s(10)
        Item {
            id: headBox
            property alias owner: g
            function activate() { g.activate() }
            Layout.fillWidth: true
            implicitHeight: head.implicitHeight + Theme.s(12)
            Rectangle {
                anchors.fill: parent
                radius: 8
                color: area.containsMouse || g.selected ? Theme.muted : "transparent"
                border.width: g.selected ? 1.5 : 0
                border.color: Qt.alpha(Theme.primary, 0.55)
            }
            RowLayout {
                id: head
                anchors.fill: parent
                anchors.leftMargin: Theme.s(4); anchors.rightMargin: Theme.s(4) + (mark.visible ? mark.width + Theme.s(6) : 0)
                spacing: Theme.s(8)
                readonly property bool roomy: g.width > Theme.s(430)
                readonly property bool tight: g.width < Theme.s(330)
                PIcon { name: g.open ? "caret-down" : "caret-right"; size: 14 }
                Text {
                    text: g.item.name || ""
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                    Layout.maximumWidth: Math.ceil(implicitWidth) + 1
                    Layout.preferredWidth: Math.ceil(implicitWidth) + 1
                    Layout.minimumWidth: Math.min(implicitWidth, Theme.s(80))
                    font.family: Theme.family; font.pixelSize: Theme.fs(14); font.weight: Font.DemiBold
                    color: Theme.foreground
                }
                Repeater {
                    model: head.roomy ? (g.item.hosts || []) : []
                    delegate: HostBadge { required property string modelData; host: modelData }
                }
                Item { Layout.fillWidth: true }
                Row {
                    visible: (g.item.counts || []).length > 0
                    spacing: Theme.s(6)
                    Repeater { model: g.item.counts || []; delegate: StatusCount { required property var modelData; count: modelData } }
                }
                Text {
                    visible: !head.tight
                    text: g.item.meta || ""
                    font.family: Theme.family; font.pixelSize: Theme.fs(12); color: Theme.mutedForeground
                }
            }
            MouseArea {
                id: area
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                cursorShape: Qt.PointingHandCursor
                onClicked: (e) => {
                    if (e.button === Qt.RightButton) { if (!g.item.isBots && (Board.profiles.list || []).length > 0) menu.popup() }
                    else g.activate()
                }
            }
            NoProfileMark {
                id: mark
                anchors.right: parent.right; anchors.rightMargin: Theme.s(4); anchors.verticalCenter: parent.verticalCenter
                on: !!g.item.noProfile; memberKey: g.item.key || ""
            }
            ProfilesMenu { id: menu; memberKey: g.item.key || "" }
        }
        Repeater {
            model: g.open ? g.kids : null
            delegate: Loader {
                id: child
                property var m: model
                Layout.fillWidth: true
                sourceComponent: m.kind === "bot" ? botC : wsC
                Component { id: wsC; WorkspaceBlock { item: child.m.item; cards: child.m.cards } }
                Component { id: botC; BotBlock { item: child.m.item; cards: child.m.cards } }
            }
        }
    }
}
