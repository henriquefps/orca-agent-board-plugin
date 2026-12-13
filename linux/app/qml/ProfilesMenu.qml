import QtQuick
import QtQuick.Controls as QQC2
import AgentBoard.Native

// "Profiles ▸": a check per profile adds or removes this project or bot; then Edit profiles…. Absent with no profile.
QQC2.Menu {
    id: m
    property string memberKey
    title: S.t("Profiles")
    Repeater {
        model: Board.profiles.list || []
        delegate: QQC2.MenuItem {
            required property var modelData
            text: modelData.name
            checkable: true
            checked: (modelData.members || []).indexOf(m.memberKey) >= 0
            onTriggered: Board.send("profiles.toggleMember", {profile: modelData.id, key: m.memberKey})
        }
    }
    QQC2.MenuSeparator {}
    QQC2.MenuItem { text: S.t("Edit profiles…"); onTriggered: Ui.editProfiles() }
}
