import QtQuick
import AgentBoard.Native

// `[icon] #42 [checks] [review]` per pull request; a click opens it. Without an answer from `gh` (state unknown) it is
// the plain #42 link.
Row {
    id: prs
    property var list: []
    spacing: Theme.s(8)
    Repeater {
        model: prs.list
        delegate: Item {
            id: pr
            required property var modelData
            readonly property string state: modelData.state || "unknown"
            readonly property bool known: state !== "unknown"
            readonly property bool final: state === "merged" || state === "closed"
            readonly property color stateColor: state === "open" ? Theme.unread : state === "merged" ? Theme.merged
                                               : known ? Theme.mutedForeground : Theme.unread
            implicitWidth: r.implicitWidth
            implicitHeight: r.implicitHeight
            Row {
                id: r
                spacing: Theme.s(3)
                PIcon {
                    visible: pr.known
                    anchors.verticalCenter: parent.verticalCenter
                    name: pr.state === "draft" ? "circle-dashed" : pr.state === "merged" ? "git-merge" : "git-pull-request"
                    size: 14; color: pr.stateColor
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "#" + pr.modelData.number
                    font.family: Theme.mono; font.pixelSize: Theme.fs(12)
                    font.strikeout: pr.state === "closed"
                    color: pr.stateColor
                }
                PIcon {
                    visible: pr.known && !pr.final && pr.modelData.ci !== "none"
                    anchors.verticalCenter: parent.verticalCenter
                    name: pr.modelData.ci === "passing" ? "check" : pr.modelData.ci === "failing" ? "x" : "clock"
                    color: pr.modelData.ci === "passing" ? Theme.passing : pr.modelData.ci === "failing" ? Theme.failed : Theme.working
                    size: 14
                }
                PIcon {
                    visible: pr.known && !pr.final && pr.modelData.review !== "none"
                    anchors.verticalCenter: parent.verticalCenter
                    name: pr.modelData.review === "approved" ? "seal-check" : pr.modelData.review === "changesRequested" ? "chat-circle-dots" : "eye"
                    color: pr.modelData.review === "approved" ? Theme.passing : pr.modelData.review === "changesRequested" ? Theme.waiting : Theme.mutedForeground
                    size: 14
                }
            }
            Tip {
                anchors.fill: parent
                text: "#" + pr.modelData.number + " · " + pr.modelData.url
                cursorShape: Qt.PointingHandCursor
                acceptedButtons: Qt.LeftButton
                onClicked: Desktop.openUrl(pr.modelData.url)
            }
        }
    }
}
