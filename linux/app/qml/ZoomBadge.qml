import QtQuick

// "125%" for about a second after a zoom change, as browsers show it. Never takes a click.
Rectangle {
    id: z
    property int percent: 100
    property bool ready: false
    onPercentChanged: if (ready) { opacity = 1; hide.restart() }
    Component.onCompleted: ready = true
    visible: opacity > 0
    opacity: 0
    Behavior on opacity { NumberAnimation { duration: 150 } }
    radius: height / 2
    color: Theme.card
    border.color: Theme.input
    border.width: 1
    width: label.implicitWidth + 28
    height: label.implicitHeight + 12
    Text {
        id: label
        anchors.centerIn: parent
        text: z.percent + "%"
        font.family: Theme.family; font.pixelSize: 13; font.weight: Font.Medium
        color: Theme.foreground
    }
    Timer { id: hide; interval: 1000; onTriggered: z.opacity = 0 }
}
