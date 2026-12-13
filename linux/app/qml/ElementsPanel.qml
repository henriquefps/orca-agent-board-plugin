import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import AgentBoard.Native

// Which parts of a card show (Settings › Card elements): `settings.set hidden`.
Rectangle {
    id: panel
    signal done()
    readonly property var elements: Board.settings.elements || []
    readonly property var hidden: elements.filter(e => !e.shown).map(e => e.id)
    radius: Theme.radiusCard
    color: Theme.card
    border.color: Theme.border
    border.width: 1
    implicitHeight: col.implicitHeight + Theme.s(28)
    function setShown(id, shown) {
        const h = hidden.filter(x => x !== id)
        if (!shown) h.push(id)
        Board.send("settings.set", {key: "hidden", value: h})
    }
    ColumnLayout {
        id: col
        anchors.fill: parent
        anchors.margins: Theme.s(14)
        spacing: Theme.s(10)
        RowLayout {
            Text {
                Layout.fillWidth: true
                text: panel.hidden.length > 0 ? S.t("Card elements · %d hidden", [panel.hidden.length]) : S.t("Card elements")
                font.family: Theme.family; font.pixelSize: Theme.fs(13); font.weight: Font.Medium
                color: Theme.foreground
            }
            QuietButton { text: S.t("Show all"); enabled: panel.hidden.length > 0; opacity: enabled ? 1 : 0.4; onClicked: Board.send("settings.set", {key: "hidden", value: []}) }
            QuietButton { text: S.t("Done"); onClicked: panel.done() }
        }
        GridLayout {
            Layout.fillWidth: true
            columns: 2
            columnSpacing: Theme.s(12)
            rowSpacing: Theme.s(4)
            Repeater {
                model: panel.elements
                delegate: QQC2.CheckBox {
                    required property var modelData
                    Layout.fillWidth: true
                    text: modelData.label
                    checked: modelData.shown
                    font.family: Theme.family; font.pixelSize: Theme.fs(12)
                    onToggled: panel.setShown(modelData.id, checked)
                }
            }
        }
        Text {
            Layout.fillWidth: true
            text: S.t("The status icon and the title always show.")
            wrapMode: Text.Wrap
            font.family: Theme.family; font.pixelSize: Theme.fs(12)
            color: Theme.mutedForeground
        }
    }
}
