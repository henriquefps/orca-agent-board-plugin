import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import AgentBoard.Native

// One orchestration Run: its objective, hosts, task counts and age; the coordinator's chat, then a card per task.
Item {
    id: r
    property var item: ({})
    property var tasks: null
    readonly property string stop: "group:" + (item.key || "")
    readonly property bool selected: Ui.selected === stop
    readonly property bool open: !!item.open
    function activate() { Ui.selected = stop; Board.send("board.toggleGroup", {key: item.key}) }
    Component.onCompleted: Ui.register(stop, headBox)
    Component.onDestruction: Ui.unregister(stop, headBox)
    implicitHeight: col.implicitHeight + Theme.s(8)

    component Eyebrow: Text {
        font.family: Theme.family; font.pixelSize: Theme.fs(12); font.weight: Font.Medium
        font.letterSpacing: 0.96; font.capitalization: Font.AllUppercase
        color: Theme.mutedForeground
        Layout.leftMargin: Theme.s(4); Layout.topMargin: Theme.s(2)
    }

    ColumnLayout {
        id: col
        width: parent.width
        spacing: Theme.s(10)
        Item {
            id: headBox
            function activate() { r.activate() }
            Layout.fillWidth: true
            implicitHeight: head.implicitHeight + Theme.s(12)
            Rectangle {
                anchors.fill: parent
                radius: 8
                color: area.containsMouse || r.selected ? Theme.muted : "transparent"
                border.width: r.selected ? 1.5 : 0
                border.color: Qt.alpha(Theme.primary, 0.55)
            }
            RowLayout {
                id: head
                anchors.fill: parent
                anchors.leftMargin: Theme.s(4); anchors.rightMargin: Theme.s(4)
                spacing: Theme.s(8)
                PIcon { Layout.alignment: Qt.AlignTop; Layout.topMargin: Theme.s(3); name: r.open ? "caret-down" : "caret-right"; size: 14 }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s(4)
                    Text {
                        Layout.fillWidth: true
                        text: r.item.title || ""
                        wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
                        font.family: Theme.family; font.pixelSize: Theme.fs(14); font.weight: Font.DemiBold
                        color: Theme.foreground
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.s(8)
                        Repeater {
                            model: r.width > Theme.s(380) ? (r.item.hosts || []) : []
                            delegate: HostBadge { required property string modelData; host: modelData }
                        }
                        Row {
                            spacing: Theme.s(6)
                            Repeater { model: r.item.counts || []; delegate: StatusCount { required property var modelData; count: modelData; runs: true } }
                        }
                        Row {
                            visible: !!r.item.review
                            spacing: Theme.s(4)
                            PIcon { name: "eye"; size: 14; color: Theme.unread; anchors.verticalCenter: parent.verticalCenter }
                            Text { text: r.item.review || ""; font.family: Theme.family; font.pixelSize: Theme.fs(12); font.weight: Font.Medium; color: Theme.unread }
                        }
                        Item { Layout.fillWidth: true }
                        Text { text: r.item.time || ""; font.family: Theme.mono; font.pixelSize: Theme.fs(12); color: Theme.mutedForeground }
                    }
                }
            }
            MouseArea {
                id: area
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                cursorShape: Qt.PointingHandCursor
                onClicked: (e) => { if (e.button === Qt.RightButton) menu.popup(); else r.activate() }
            }
            QQC2.Menu {
                id: menu
                QQC2.MenuItem { text: S.t("Copy Run id"); onTriggered: Ui.copy(r.item.runId, r.item.runId) }
            }
        }
        ColumnLayout {
            visible: r.open
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s(22)
            spacing: Theme.s(10)
            Eyebrow { visible: !!r.item.coordinator; text: S.t("Coordinator") }
            Loader {
                active: !!r.item.coordinator
                visible: active
                Layout.fillWidth: true
                sourceComponent: Card { item: r.item.coordinator || ({}) }
            }
            Eyebrow { visible: !!r.item.tasksLabel; text: r.item.tasksLabel || "" }
            Repeater {
                model: r.open ? r.tasks : null
                delegate: RunTaskCard { Layout.fillWidth: true }
            }
            QuietButton {
                visible: !!r.item.more
                Layout.leftMargin: Theme.s(6)
                icon: r.item.more && r.item.more.expanded ? "caret-down" : "caret-right"
                text: r.item.more ? r.item.more.text : ""
                onClicked: Board.send("runs.toggleTasks", {key: r.item.key})
            }
            Text {
                visible: !!r.item.empty
                Layout.leftMargin: Theme.s(6)
                text: r.item.empty || ""
                font.family: Theme.family; font.pixelSize: Theme.fs(12); color: Theme.mutedForeground
            }
        }
    }
}
