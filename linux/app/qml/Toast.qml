import QtQuick

// One toast at a time at the bottom of the window; a new one replaces it.
Rectangle {
    id: toast
    property string tone: "info"
    property alias text: label.text
    function show(text, tone, seconds) {
        label.text = text
        toast.tone = tone
        timer.interval = Math.max(2, seconds || 3) * 1000
        timer.restart()
        opacity = 1
    }
    visible: opacity > 0
    opacity: 0
    Behavior on opacity { NumberAnimation { duration: 160 } }
    radius: Theme.radiusControl
    color: Theme.card
    border.width: 1
    border.color: tone === "danger" ? Theme.failed : tone === "warning" ? Theme.waiting : Theme.input
    width: Math.min(label.implicitWidth + Theme.s(32), parent ? parent.width - Theme.s(32) : 400)
    height: label.implicitHeight + Theme.s(20)
    Text {
        id: label
        anchors.fill: parent
        anchors.leftMargin: Theme.s(16); anchors.rightMargin: Theme.s(16)
        verticalAlignment: Text.AlignVCenter
        wrapMode: Text.Wrap
        maximumLineCount: 4
        elide: Text.ElideRight
        font.family: Theme.family; font.pixelSize: Theme.fs(12)
        color: Theme.foreground
    }
    MouseArea { anchors.fill: parent; onClicked: toast.opacity = 0 }
    Timer { id: timer; onTriggered: toast.opacity = 0 }
}
