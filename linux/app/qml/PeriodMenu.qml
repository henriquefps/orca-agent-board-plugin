import QtQuick
import QtQuick.Controls as QQC2
import AgentBoard.Native

// Recent's period (right-click on the pill): picks it and turns Recent on.
QQC2.Menu {
    id: m
    property var periods: []
    property int current: 0
    Repeater {
        model: m.periods
        delegate: QQC2.MenuItem {
            required property int modelData
            text: modelData === 1 ? S.t("1 day") : S.t("%d days", [modelData])
            checkable: true
            checked: modelData === m.current
            onTriggered: Board.send("board.setRecentDays", {days: modelData})
        }
    }
}
