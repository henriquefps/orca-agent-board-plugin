import QtQuick
import QtQuick.Controls as QQC2

// Hover and a Plasma tooltip for any area: `text` shows after Plasma's usual delay.
MouseArea {
    id: area
    property string text
    hoverEnabled: true
    acceptedButtons: Qt.NoButton
    QQC2.ToolTip.visible: containsMouse && text.length > 0
    QQC2.ToolTip.text: text
    QQC2.ToolTip.delay: 600
}
