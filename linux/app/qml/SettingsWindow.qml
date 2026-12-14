import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kirigamiaddons.formcard as FormCard
import AgentBoard.Native

// Settings: a short list of screens on the left, one screen on the right, in Plasma's own form style. Every change
// goes to the engine (`settings.set`, `profiles.save`, `machines.*`) and saves at once.
Kirigami.ApplicationWindow {
    id: settings
    title: S.t("Settings") + " — Orca Agents"
    width: 880
    height: 640
    minimumWidth: 640
    minimumHeight: 420
    visible: false
    pageStack.globalToolBar.style: Kirigami.ApplicationHeaderStyle.None

    property string screen: "appearance"
    readonly property var v: Board.settings.values || ({})
    readonly property var screens: [
        {id: "appearance", title: S.t("Appearance"), icon: "circle-half", group: S.t("Preferences"),
         blurb: S.t("How Orca Agents looks: light, dark, or the same as Plasma.")},
        {id: "board", title: S.t("Board"), icon: "kanban", group: S.t("Preferences"), blurb: S.t("What the board reads and shows.")},
        {id: "profiles", title: S.t("Profiles"), icon: "folder", group: S.t("Preferences"),
         blurb: S.t("Named sets of projects and bots. The picker at the top of the board shows one profile, or All; the quick switcher and the tray count always cover everything.")},
        {id: "switcher", title: S.t("Quick switcher"), icon: "keyboard", group: S.t("Preferences"),
         blurb: S.t("A shortcut that opens a search over every agent on every machine, from any app, and the board's own keys.")},
        {id: "connection", title: S.t("Connection"), icon: "plugs-connected", group: S.t("App"),
         blurb: S.t("How the board reaches each machine: OrcaLink, Orca's pairing protocol, or the Orca CLI.")},
        {id: "window", title: S.t("Window"), icon: "desktop", group: S.t("App"), blurb: S.t("The window's width and the board's zoom.")},
        {id: "orca", title: "Orca", icon: "git-branch", group: S.t("App"),
         blurb: S.t("Where Orca Agents finds Orca's command line, which it reads the agents from.")}
    ]
    readonly property var current: screens.find(s => s.id === screen) || screens[0]

    function openAt(s) {
        if (s) screen = s
        show()
        raise()
        requestActivate()
    }
    function set(key, value) { Board.send("settings.set", {key: key, value: value}) }
    onClosing: (close) => { close.accepted = false; settings.hide() }
    Shortcut { sequence: StandardKey.Close; onActivated: settings.hide() }
    Shortcut { sequence: "Escape"; onActivated: settings.hide() }

    pageStack.initialPage: Kirigami.Page {
        globalToolBarStyle: Kirigami.ApplicationHeaderStyle.None
        padding: 0
        RowLayout {
            anchors.fill: parent
            spacing: 0

            QQC2.ScrollView {
                Layout.preferredWidth: 240
                Layout.fillHeight: true
                ListView {
                    model: settings.screens
                    section.property: "group"
                    section.delegate: Kirigami.ListSectionHeader { required property string section; width: ListView.view.width; text: section }
                    delegate: QQC2.ItemDelegate {
                        id: entry
                        required property var modelData
                        width: ListView.view.width
                        highlighted: settings.screen === modelData.id
                        onClicked: settings.screen = modelData.id
                        contentItem: RowLayout {
                            spacing: Kirigami.Units.largeSpacing
                            PIcon { name: entry.modelData.icon; size: 18; fixedSize: true; color: entry.highlighted ? Kirigami.Theme.highlightedTextColor : Kirigami.Theme.textColor }
                            QQC2.Label { Layout.fillWidth: true; text: entry.modelData.title; elide: Text.ElideRight }
                        }
                    }
                }
            }
            Kirigami.Separator { Layout.fillHeight: true }
            QQC2.ScrollView {
                id: pane
                Layout.fillWidth: true
                Layout.fillHeight: true
                contentWidth: availableWidth
                ColumnLayout {
                    width: pane.availableWidth
                    spacing: 0
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.margins: Kirigami.Units.gridUnit
                        spacing: Kirigami.Units.smallSpacing
                        Kirigami.Heading { text: settings.current.title; level: 2 }
                        QQC2.Label { Layout.fillWidth: true; text: settings.current.blurb; wrapMode: Text.Wrap; opacity: 0.7 }
                    }
                    Loader {
                        Layout.fillWidth: true
                        sourceComponent: ({appearance: appearanceC, board: boardC, profiles: profilesC, switcher: switcherC,
                                           connection: connectionC, window: windowC, orca: orcaC})[settings.screen]
                    }
                    Item { Layout.preferredHeight: Kirigami.Units.gridUnit }
                }
            }
        }
    }

    Component {
        id: appearanceC
        ColumnLayout {
            FormCard.FormCard {
                FormCard.FormComboBoxDelegate {
                    text: S.t("Theme")
                    description: S.t("System follows Plasma's colour scheme and changes with it. Light and Dark keep the board that way whatever Plasma does; window frames, menus and dialogs stay Plasma's.")
                    model: Board.settings.appearances || []
                    textRole: "title"
                    valueRole: "id"
                    currentIndex: model.findIndex(a => a.id === settings.v.appearance)
                    onActivated: settings.set("appearance", currentValue)
                }
            }
        }
    }

    Component {
        id: boardC
        ColumnLayout {
            FormCard.FormCard {
                FormCard.FormComboBoxDelegate {
                    text: S.t("Default view")
                    description: S.t("The view the board opens on at launch. You can still switch at any time with the List, Projects, Tree and Runs control.")
                    model: Board.header.views || []
                    textRole: "title"; valueRole: "id"
                    currentIndex: model.findIndex(x => x.id === settings.v.defaultView)
                    onActivated: settings.set("defaultView", currentValue)
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormComboBoxDelegate {
                    text: S.t("Recent period")
                    description: S.t("How far back the Recent filter looks: it hides workspaces whose last activity is older. Workspaces that need you or run always show. The Recent pill on the board turns the filter on; right-click it to change the period there too.")
                    model: (Board.board.recentPeriods || []).map(d => ({id: d, title: d === 1 ? S.t("1 day") : S.t("%d days", [d])}))
                    textRole: "title"; valueRole: "id"
                    currentIndex: model.findIndex(x => x.id === settings.v.recentDays)
                    onActivated: settings.set("recentDays", currentValue)
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormSwitchDelegate {
                    text: S.t("Floating workspace chats")
                    description: S.t("Shows chats that Orca keeps outside any worktree. Off hides them from every view and from the tray count.")
                    checked: !!settings.v.floatingChats
                    onToggled: settings.set("floatingChats", checked)
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormSwitchDelegate {
                    text: S.t("Show bots board")
                    description: S.t("Pins one Bots group, with the chats of every bot on every machine, at the top of List, Projects and Tree, and takes those chats out of the rest of the board. Off shows Bots as a regular project.")
                    checked: !!settings.v.showBotsBoard
                    onToggled: settings.set("showBotsBoard", checked)
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormSwitchDelegate {
                    text: S.t("Bring Orca to the front after opening")
                    description: S.t("When you press a card, Orca's window comes forward as well as selecting the agent. Off selects the agent and leaves Orca where it is.")
                    checked: !!settings.v.bringOrcaToFront
                    onToggled: settings.set("bringOrcaToFront", checked)
                }
            }
            FormCard.FormHeader { title: S.t("Card elements") }
            FormCard.FormCard {
                Repeater {
                    model: Board.settings.elements || []
                    delegate: FormCard.FormCheckDelegate {
                        required property var modelData
                        text: modelData.label
                        checked: modelData.shown
                        onToggled: {
                            const h = (Board.settings.elements || []).filter(e => !e.shown && e.id !== modelData.id).map(e => e.id)
                            if (!checked) h.push(modelData.id)
                            settings.set("hidden", h)
                        }
                    }
                }
            }
        }
    }

    Component {
        id: windowC
        ColumnLayout {
            FormCard.FormCard {
                FormCard.FormSpinBoxDelegate {
                    label: S.t("Minimum width")
                    from: (Board.settings.widthRange || [300, 1400])[0]; to: (Board.settings.widthRange || [300, 1400])[1]
                    stepSize: 20
                    value: settings.v.minWidth || 380
                    onValueModified: settings.set("minWidth", value)
                }
                FormCard.FormTextDelegate { description: S.t("The window cannot be made narrower than this.") }
                FormCard.FormDelegateSeparator {}
                FormCard.FormSpinBoxDelegate {
                    label: S.t("Maximum width")
                    from: (Board.settings.widthRange || [300, 1400])[0]; to: (Board.settings.widthRange || [300, 1400])[1]
                    stepSize: 20
                    value: settings.v.maxWidth || 520
                    onValueModified: settings.set("maxWidth", value)
                }
                FormCard.FormTextDelegate { description: S.t("The window cannot be made wider than this, also when maximized or tiled. Height is free.") }
                FormCard.FormDelegateSeparator {}
                FormCard.FormComboBoxDelegate {
                    text: S.t("Zoom")
                    description: S.t("The board's and the switcher's size: Ctrl+= and Ctrl+− step through it, Ctrl+0 goes back to 100%.")
                    model: (Board.settings.zoomSteps || []).map(z => ({id: z, title: z + "%"}))
                    textRole: "title"; valueRole: "id"
                    currentIndex: model.findIndex(x => x.id === settings.v.zoom)
                    onActivated: settings.set("zoom", currentValue)
                }
            }
        }
    }

    Component {
        id: orcaC
        ColumnLayout {
            FormCard.FormCard {
                FormCard.FormTextFieldDelegate {
                    label: S.t("Orca CLI path")
                    text: settings.v.cliPath || ""
                    placeholderText: "~/.config/orca/linux-orca-cli-shim/orca"
                    onEditingFinished: settings.set("cliPath", text)
                }
                FormCard.FormTextDelegate {
                    description: Board.settings.cliResolved
                        ? S.t("Using %@. Empty uses the CLI that Orca installs for this user; fill it in to use another copy.", [Board.settings.cliResolved])
                        : S.t("Orca CLI not found: the board stays empty until this points at the orca command.")
                }
            }
        }
    }

    Component {
        id: switcherC
        ColumnLayout {
            FormCard.FormCard {
                FormCard.FormSwitchDelegate {
                    text: S.t("Global shortcut")
                    description: S.t("Opens the quick switcher from any app, even when the board window is hidden. Off frees the keys for other apps.")
                    checked: settings.v.switcherEnabled !== false
                    onToggled: settings.set("switcherEnabled", checked)
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormButtonDelegate {
                    text: S.t("Shortcut: %@", [Desktop.switcherShortcut])
                    description: S.t("Change it in System Settings › Keyboard › Shortcuts › Orca Agents › Quick switcher. The default is Meta+Space, or Alt+Space when Meta+Space is taken.")
                    enabled: settings.v.switcherEnabled !== false
                    onClicked: Desktop.openShortcutSettings()
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormSwitchDelegate {
                    text: S.t("Notify when an agent needs you")
                    description: S.t("A Plasma notification when an agent starts needing you; clicking it opens the switcher on that agent. The tray count is always there: clicking it opens the switcher on the first agent that needs you.")
                    checked: !!settings.v.notifyNeedsYou
                    onToggled: settings.set("notifyNeedsYou", checked)
                }
            }
            FormCard.FormHeader { title: S.t("In the switcher") }
            FormCard.FormCard {
                Repeater {
                    model: [["↑ ↓", S.t("Move between rows")], ["Enter", S.t("Open in Orca and close")],
                            ["Ctrl+Enter", S.t("Open and bring Orca to the front, whatever the setting")],
                            ["Ctrl+C", S.t("Copy the Orca session id")], ["Esc", S.t("Close (clicking elsewhere closes it too)")]]
                    delegate: FormCard.FormTextDelegate { required property var modelData; text: modelData[0]; description: modelData[1] }
                }
            }
            FormCard.FormSectionText {
                text: S.t("The switcher lists every agent on every machine: needs you first, then what you opened last (Recent), then running, then by last activity. Typing also finds projects (Enter opens the project's main workspace) and workspaces without a chat, and ranks everything by name, title, project, workspace, bot name and last message. It follows the board's host picker and the Floating workspace chats setting, not the filter pills.")
            }
            FormCard.FormHeader { title: S.t("On the board") }
            FormCard.FormCard {
                Repeater {
                    model: [["↑ ↓  j k", S.t("Move the selection between cards")], ["Enter", S.t("Open the selected card")],
                            ["R", S.t("Mark its workspace as read")], ["F2", S.t("Rename the selected chat")],
                            ["← →", S.t("Collapse or expand a Projects group")], ["Ctrl+F", S.t("Search")],
                            ["Esc", S.t("Clear the search, then the selection")], ["Ctrl+R", S.t("Refresh now")],
                            ["Ctrl+= Ctrl+− Ctrl+0", S.t("Zoom in, out, actual size")], ["Ctrl+1 … Ctrl+9", S.t("Show a profile (Ctrl+Alt+0: All)")]]
                    delegate: FormCard.FormTextDelegate { required property var modelData; text: modelData[0]; description: modelData[1] }
                }
            }
        }
    }

    Component {
        id: profilesC
        ColumnLayout {
            id: pc
            property string selectedId: ""
            readonly property var list: Board.profiles.list || []
            readonly property var sel: list.find(p => p.id === selectedId) || list[0]
            function save(next, select) {
                Ui.request("profiles.save", {profiles: next}, (ok, r) => {
                    if (ok && select !== undefined && r.ids) pc.selectedId = r.ids[select] || ""
                })
            }
            function copyList() { return list.map(p => ({id: p.id, name: p.name, members: (p.members || []).slice()})) }

            FormCard.FormCard {
                FormCard.FormPlaceholderMessageDelegate {
                    visible: pc.list.length === 0
                    text: S.t("No profiles yet. Add one, pick its projects, then choose it from the picker at the top of the board (Ctrl+1 to Ctrl+9).")
                }
                Repeater {
                    model: pc.list
                    delegate: FormCard.AbstractFormDelegate {
                        id: prow
                        required property var modelData
                        required property int index
                        highlighted: pc.sel && pc.sel.id === modelData.id
                        onClicked: pc.selectedId = modelData.id
                        contentItem: RowLayout {
                            spacing: Kirigami.Units.smallSpacing
                            QQC2.Label { text: prow.index < 9 ? "Ctrl+" + (prow.index + 1) : ""; opacity: 0.6; Layout.preferredWidth: Kirigami.Units.gridUnit * 3 }
                            QQC2.TextField {
                                Layout.fillWidth: true
                                text: prow.modelData.name
                                onEditingFinished: if (text.trim() && text !== prow.modelData.name) {
                                    const next = pc.copyList(); next[prow.index].name = text.trim(); pc.save(next)
                                }
                                onActiveFocusChanged: if (activeFocus) pc.selectedId = prow.modelData.id
                            }
                            QQC2.Label { text: S.t("%d selected", [(prow.modelData.members || []).length]); opacity: 0.6 }
                            QQC2.ToolButton {
                                icon.name: "arrow-up"; enabled: prow.index > 0
                                QQC2.ToolTip.text: S.t("Move up"); QQC2.ToolTip.visible: hovered
                                onClicked: { const n = pc.copyList(); const x = n.splice(prow.index, 1)[0]; n.splice(prow.index - 1, 0, x); pc.save(n) }
                            }
                            QQC2.ToolButton {
                                icon.name: "arrow-down"; enabled: prow.index < pc.list.length - 1
                                QQC2.ToolTip.text: S.t("Move down"); QQC2.ToolTip.visible: hovered
                                onClicked: { const n = pc.copyList(); const x = n.splice(prow.index, 1)[0]; n.splice(prow.index + 1, 0, x); pc.save(n) }
                            }
                            QQC2.ToolButton {
                                icon.name: "edit-delete"
                                QQC2.ToolTip.text: S.t("Delete profile"); QQC2.ToolTip.visible: hovered
                                onClicked: { const n = pc.copyList(); n.splice(prow.index, 1); pc.save(n) }
                            }
                        }
                    }
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormButtonDelegate {
                    text: S.t("Add profile")
                    icon.name: "list-add"
                    onClicked: { const n = pc.copyList(); n.push({name: S.t("Profile %d", [n.length + 1]), members: []}); pc.save(n, n.length - 1) }
                }
            }
            FormCard.FormHeader {
                visible: !!pc.sel
                title: pc.sel ? S.t("In %@", [pc.sel.name]) : ""
            }
            FormCard.FormCard {
                visible: !!pc.sel
                Repeater {
                    model: [["project", S.t("Projects")], ["bot", S.t("Bots")]]
                    delegate: ColumnLayout {
                        id: kindBox
                        required property var modelData
                        readonly property var items: (Board.profiles.candidates || []).filter(c => c.kind === modelData[0])
                        visible: modelData[0] === "project" || items.length > 0
                        Layout.fillWidth: true
                        Layout.margins: Kirigami.Units.largeSpacing
                        QQC2.Label { text: kindBox.modelData[1]; font.weight: Font.Medium }
                        QQC2.Label { visible: kindBox.items.length === 0; text: S.t("Nothing on the board yet."); opacity: 0.6 }
                        GridLayout {
                            Layout.fillWidth: true
                            columns: 2
                            Repeater {
                                model: kindBox.items
                                delegate: QQC2.CheckBox {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    text: modelData.name
                                    opacity: modelData.seen ? 1 : 0.6
                                    checked: pc.sel ? (pc.sel.members || []).indexOf(modelData.key) >= 0 : false
                                    onToggled: Board.send("profiles.toggleMember", {profile: pc.sel.id, key: modelData.key})
                                    QQC2.ToolTip.text: modelData.seen ? modelData.key : S.t("%@: not on the board now", [modelData.key])
                                    QQC2.ToolTip.visible: hovered
                                    QQC2.ToolTip.delay: 600
                                }
                            }
                        }
                    }
                }
            }
            FormCard.FormSectionText {
                visible: !!pc.sel
                text: S.t("A project counts on every machine it is on. Muted names are saved here but not on the board now; they stay until you untick them.")
            }
        }
    }

    Component {
        id: connectionC
        ColumnLayout {
            id: cc
            readonly property var hosts: Board.machines.hosts || []
            property string addMessage: ""
            property bool adding: false
            FormCard.FormCard {
                FormCard.FormTextDelegate {
                    text: Board.machines.linked || ""
                    description: S.t("A paired machine streams its changes (chats, terminal agents, workspaces) to the board over Orca's pairing protocol, end-to-end encrypted. The others are read with the Orca CLI. If a connection drops, the board reads that machine through the CLI until it is back.")
                }
            }
            // Which machines give suggested replies (always on; they need OrcaLink and a host that offers them).
            FormCard.FormCard {
                FormCard.AbstractFormDelegate {
                    background: null
                    contentItem: RowLayout {
                        spacing: Kirigami.Units.largeSpacing
                        PIcon { name: "plugs-connected"; size: 14; Layout.alignment: Qt.AlignTop }
                        QQC2.Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: Board.machines.suggestions || ""; opacity: 0.8 }
                    }
                }
            }
            FormCard.FormHeader { title: S.t("Machines") }
            FormCard.FormCard {
                Repeater {
                    model: cc.hosts
                    delegate: FormCard.AbstractFormDelegate {
                        id: hrow
                        required property var modelData
                        readonly property var link: modelData.link
                        readonly property string phase: link ? link.phase : "unpaired"
                        background: null
                        contentItem: ColumnLayout {
                            spacing: Kirigami.Units.smallSpacing
                            RowLayout {
                                spacing: Kirigami.Units.largeSpacing
                                PIcon {
                                    fixedSize: true; size: 20
                                    name: hrow.phase === "connected" ? "plugs-connected" : hrow.phase === "unpaired" || hrow.phase === "stopped" ? "plug" : "link-break"
                                    color: hrow.phase === "connected" ? Theme.passing : hrow.phase === "unpaired" || hrow.phase === "stopped" ? Kirigami.Theme.disabledTextColor : Theme.waiting
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 0
                                    RowLayout {
                                        Rectangle {
                                            width: 8; height: 8; radius: 4
                                            color: hrow.modelData.state === "online" ? Theme.passing : hrow.modelData.state === "degraded" ? Theme.waiting
                                                 : hrow.modelData.state === "offline" ? Theme.failed : Kirigami.Theme.disabledTextColor
                                        }
                                        QQC2.Label { text: hrow.modelData.display; font.weight: Font.Medium }
                                        QQC2.Label { visible: !!hrow.modelData.statusText; text: hrow.modelData.statusText; opacity: 0.7 }
                                    }
                                    QQC2.Label {
                                        Layout.fillWidth: true
                                        text: hrow.link ? hrow.link.stateText : S.t("Not known to OrcaLink yet: read through the CLI.")
                                        wrapMode: Text.Wrap; opacity: 0.7
                                    }
                                }
                                QQC2.BusyIndicator { visible: !!(hrow.link && hrow.link.busy); running: visible; Layout.preferredHeight: Kirigami.Units.gridUnit * 1.5; Layout.preferredWidth: Layout.preferredHeight }
                                QQC2.Button {
                                    visible: !!hrow.link
                                    enabled: !(hrow.link && hrow.link.busy)
                                    text: hrow.link && hrow.link.paired ? S.t("Unpair") : S.t("Pair")
                                    icon.name: hrow.link && hrow.link.paired ? "network-disconnect" : "network-connect"
                                    onClicked: Board.send(hrow.link.paired ? "machines.unpair" : "machines.pair", {key: hrow.modelData.key})
                                }
                            }
                            RowLayout {
                                visible: !hrow.modelData.isLocal && !!hrow.modelData.key
                                Layout.leftMargin: 20 + Kirigami.Units.largeSpacing
                                QQC2.Label { text: S.t("SSH login"); opacity: 0.7 }
                                QQC2.TextField {
                                    Layout.preferredWidth: Kirigami.Units.gridUnit * 16
                                    text: hrow.modelData.login || ""
                                    placeholderText: hrow.modelData.defaultLogin || ""
                                    onEditingFinished: if (text !== (hrow.modelData.login || "")) Board.send("machines.setLogin", {key: hrow.modelData.key, login: text})
                                    QQC2.ToolTip.text: S.t("Pair and Unpair run orca pair in an SSH shell on this server (key-based SSH, no password prompt). Empty uses this computer's user at the server's address.")
                                    QQC2.ToolTip.visible: hovered
                                    QQC2.ToolTip.delay: 600
                                }
                            }
                            QQC2.Label {
                                visible: !!(hrow.link && hrow.link.note)
                                Layout.fillWidth: true
                                Layout.leftMargin: 20 + Kirigami.Units.largeSpacing
                                text: hrow.link && hrow.link.note ? hrow.link.note.text : ""
                                color: hrow.link && hrow.link.note ? Theme.toneColor(hrow.link.note.tone) : Kirigami.Theme.textColor
                                wrapMode: Text.Wrap
                            }
                        }
                    }
                }
            }
            FormCard.FormHeader { visible: (Board.machines.hidden || []).length > 0; title: S.t("Not shown") }
            FormCard.FormCard {
                visible: (Board.machines.hidden || []).length > 0
                Repeater {
                    model: Board.machines.hidden || []
                    delegate: FormCard.FormTextDelegate { required property var modelData; text: modelData.name; description: modelData.reason }
                }
            }
            FormCard.FormHeader { title: S.t("Add a machine") }
            FormCard.FormCard {
                FormCard.FormTextFieldDelegate { id: addName; label: S.t("Name"); placeholderText: "MacBook Air" }
                FormCard.FormDelegateSeparator {}
                FormCard.FormTextFieldDelegate { id: addLogin; label: S.t("SSH login"); placeholderText: "user@100.64.0.1" }
                FormCard.FormDelegateSeparator {}
                FormCard.FormButtonDelegate {
                    text: cc.adding ? S.t("Adding…") : S.t("Add and pair")
                    description: cc.addMessage.length > 0 ? cc.addMessage
                        : S.t("For an Orca machine this computer's Orca does not know yet: runs orca pair on it over SSH (key-based), saves it as an Orca environment, then pairs its OrcaLink. Up to a minute.")
                    enabled: !cc.adding && addName.text.trim().length > 0 && addLogin.text.indexOf("@") > 0
                    onClicked: {
                        cc.adding = true
                        cc.addMessage = ""
                        Ui.request("machines.add", {name: addName.text.trim(), login: addLogin.text.trim()}, (ok, r, err) => {
                            cc.adding = false
                            cc.addMessage = ok ? S.t("Paired: this computer is device %@ on %@.", [r.device, r.label]) : (err.message || "")
                        })
                    }
                }
            }
            FormCard.FormSectionText {
                text: S.t("Pairing runs orca pair on the machine (in an SSH shell for a paired server) and keeps this computer's device credential in the Secret Service only. Unpair revokes the device on the machine and deletes the credential. Opening agents still goes through Orca's runtime and CLI.")
            }
        }
    }
}
