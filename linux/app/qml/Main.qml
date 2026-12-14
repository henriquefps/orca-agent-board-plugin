import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import QtCore
import org.kde.kirigami as Kirigami
import AgentBoard.Native

// The board window: a normal Plasma window (KWin draws its frame) that remembers its size. Closing it keeps the
// tray; Quit exits. The quick switcher and Settings are windows of their own.
Kirigami.ApplicationWindow {
    id: win
    title: "Agent Board"
    width: 460
    height: 820
    minimumWidth: Math.round((Board.settings.values || {}).minWidth || 380)
    maximumWidth: Math.max(minimumWidth, Math.round((Board.settings.values || {}).maxWidth || 520))
    minimumHeight: 360
    visible: !startHidden
    color: Theme.background
    pageStack.globalToolBar.style: Kirigami.ApplicationHeaderStyle.None
    pageStack.columnView.columnResizeMode: Kirigami.ColumnView.SingleColumn

    function showBoard() {
        win.show()
        win.raise()
        win.requestActivate()
    }
    function openSwitcher(key) { switcher.openOn(key || "") }
    function chooseInSwitcher(key) { switcher.openOn(key, true) }
    function openSettings(screen) { settingsWindow.openAt(screen || "") }

    Settings {
        category: "window"
        property alias width: win.width
        property alias height: win.height
    }

    onClosing: (close) => { close.accepted = false; win.hide() }

    Connections {
        target: Board
        function onToast(text, tone, seconds) { toast.show(text, tone, seconds) }
    }
    Connections {
        target: Ui
        function onLocalToast(text, tone) { toast.show(text, tone, 2) }
        function onEditProfiles() { win.openSettings("profiles") }
    }

    // Zoom (the Mac's steps), refresh, profiles, search; the rest are KDE's standard keys.
    Shortcut { sequences: [StandardKey.ZoomIn, "Ctrl+="]; onActivated: Board.send("settings.zoom", {action: "in"}) }
    Shortcut { sequences: [StandardKey.ZoomOut, "Ctrl+-"]; onActivated: Board.send("settings.zoom", {action: "out"}) }
    Shortcut { sequence: "Ctrl+0"; onActivated: Board.send("settings.zoom", {action: "actual"}) }
    Shortcut { sequences: ["Ctrl+R", StandardKey.Refresh]; onActivated: Board.send("board.refresh") }
    Shortcut { sequence: StandardKey.Find; onActivated: header.search.focusField() }
    Shortcut { sequence: StandardKey.Preferences; onActivated: win.openSettings("") }
    Shortcut { sequence: StandardKey.Quit; onActivated: Desktop.quit() }
    Shortcut { sequence: StandardKey.Close; onActivated: win.hide() }
    Shortcut { sequence: "Ctrl+Alt+0"; onActivated: Board.send("profiles.set", {profile: ""}) }
    Repeater {
        model: 9
        delegate: Item {
            required property int index
            Shortcut {
                sequence: "Ctrl+" + (index + 1)
                onActivated: {
                    const list = Board.profiles.list || []
                    if (index < list.length) Board.send("profiles.set", {profile: list[index].id})
                }
            }
        }
    }

    pageStack.initialPage: Kirigami.Page {
        globalToolBarStyle: Kirigami.ApplicationHeaderStyle.None
        padding: 0
        background: Rectangle { color: Theme.background }

        ColumnLayout {
            anchors.fill: parent
            spacing: 0
            Header {
                id: header
                z: 2
                Layout.fillWidth: true
                onOpenSettings: (screen) => win.openSettings(screen)
                onToggleElements: elementsOpen = !elementsOpen
                onLeaveSearch: { board.forceActiveFocus(); if ((Board.board.stops || []).length > 0) Ui.select(Board.board.stops[0]) }
            }
            Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.border }
            BoardView {
                id: board
                Layout.fillWidth: true
                Layout.fillHeight: true
                onFocusSearch: header.search.focusField()
            }
        }
        ZoomBadge {
            anchors.horizontalCenter: parent.horizontalCenter
            y: header.height + 12
            percent: Board.header.zoom || 100
        }
        Toast {
            id: toast
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Theme.s(16)
            z: 10
        }
    }

    Switcher {
        id: switcher
        onReplied: (stop) => { win.showBoard(); replySelect.stop = stop; replySelect.restart() }
    }
    Timer { id: replySelect; property string stop; interval: 150; onTriggered: Ui.select(stop) }
    SettingsWindow { id: settingsWindow }
    CloseMergedDialog { id: closeDialog }
    Connections {
        target: Board
        function onCloseChanged() { if (Board.close.open && !win.visible) win.showBoard() }
    }
}
