import QtQuick
import AgentBoard.Native

// One row of pills, wrapping when narrow: the status pills, a thin divider, the scope pills.
Flow {
    id: flow
    readonly property var pills: Board.board.pills || ({status: [], scope: []})
    spacing: Theme.s(6)
    Repeater {
        model: flow.pills.status
        delegate: Pill { required property var modelData; pill: modelData; periods: Board.board.recentPeriods || [] }
    }
    Item {
        width: Theme.s(5)
        height: Theme.s(Theme.controlHeight)
        Rectangle { anchors.centerIn: parent; width: 1; height: Theme.s(16); color: Theme.input }
    }
    Repeater {
        model: flow.pills.scope
        delegate: Pill { required property var modelData; pill: modelData; periods: Board.board.recentPeriods || [] }
    }
}
