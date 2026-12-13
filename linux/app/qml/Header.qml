import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import AgentBoard.Native

// The profile picker, the view control, the machines chip and the settings menu; the search; the pills. Narrow, the
// view control gets its own row.
Item {
    id: header
    property bool elementsOpen: false
    property alias search: searchField
    signal openSettings(string screen)
    signal toggleElements()
    signal leaveSearch()
    implicitHeight: col.implicitHeight + Theme.s(28)

    readonly property bool narrow: picker.implicitWidth + segWide.implicitWidth + chip.implicitWidth + gear.implicitWidth + Theme.s(40) > width - Theme.s(40)

    ColumnLayout {
        id: col
        anchors.fill: parent
        anchors.leftMargin: Theme.s(20); anchors.rightMargin: Theme.s(20)
        anchors.topMargin: Theme.s(16); anchors.bottomMargin: Theme.s(12)
        spacing: Theme.s(12)

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s(8)
            ProfilePicker { id: picker; Layout.leftMargin: -Theme.s(8); onEditProfiles: header.openSettings("profiles") }
            Item { Layout.fillWidth: true }
            SegmentedControl { id: segWide; visible: !header.narrow; views: Board.header.views || []; current: Board.header.view || "" }
            MachinesChip { id: chip }
            Item {
                id: gear
                implicitWidth: Theme.s(Theme.controlHeight)
                implicitHeight: Theme.s(Theme.controlHeight)
                Rectangle { anchors.fill: parent; radius: 8; color: header.elementsOpen ? Theme.accent : gearArea.containsMouse || gearMenu.visible ? Theme.muted : "transparent" }
                PIcon {
                    anchors.centerIn: parent
                    name: "gear"; size: 16
                    color: gearArea.containsMouse || header.elementsOpen ? Theme.foreground : Theme.mutedForeground
                }
                Tip {
                    id: gearArea
                    anchors.fill: parent
                    text: (Board.settings.elementsTooltip || "") + "\n" + S.t("Settings…")
                    acceptedButtons: Qt.LeftButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: gearMenu.popup(gear, gear.width - gearMenu.width, gear.height + 4)
                }
                QQC2.Menu {
                    id: gearMenu
                    QQC2.MenuItem { text: Board.settings.elementsTooltip || S.t("Card elements"); checkable: true; checked: header.elementsOpen; onTriggered: header.toggleElements() }
                    QQC2.MenuItem { text: S.t("Settings…") + "\tCtrl+Shift+,"; icon.name: "configure"; onTriggered: header.openSettings("") }
                    QQC2.MenuSeparator {}
                    QQC2.MenuItem { text: S.t("Refresh") + "\tCtrl+R"; icon.name: "view-refresh"; onTriggered: Board.send("board.refresh") }
                    QQC2.MenuItem { text: S.t("Close Merged Worktrees…"); icon.name: "edit-clear-history"; enabled: !!Board.board.closeMerged; onTriggered: Board.send("close.open") }
                    QQC2.MenuItem { text: S.t("Zoom In") + "\tCtrl+="; icon.name: "zoom-in"; onTriggered: Board.send("settings.zoom", {action: "in"}) }
                    QQC2.MenuItem { text: S.t("Zoom Out") + "\tCtrl+−"; icon.name: "zoom-out"; onTriggered: Board.send("settings.zoom", {action: "out"}) }
                    QQC2.MenuItem { text: S.t("Actual Size") + "\tCtrl+0"; icon.name: "zoom-original"; onTriggered: Board.send("settings.zoom", {action: "actual"}) }
                    QQC2.MenuSeparator {}
                    QQC2.MenuItem { text: S.t("Quick switcher") + "\t" + Desktop.switcherShortcut; icon.name: "search"; onTriggered: Desktop.switcherRequested("") }
                    QQC2.MenuItem { text: S.t("Quit Agent Board") + "\tCtrl+Q"; icon.name: "application-exit"; onTriggered: Desktop.quit() }
                }
            }
        }
        SegmentedControl { visible: header.narrow; views: Board.header.views || []; current: Board.header.view || "" }
        SearchField {
            id: searchField
            Layout.fillWidth: true
            placeholder: Board.header.searchPlaceholder || ""
            onLeave: header.leaveSearch()
        }
        ElementsPanel { visible: header.elementsOpen; Layout.fillWidth: true; onDone: header.toggleElements() }
        Pills { Layout.fillWidth: true; z: 2 }
    }
}
