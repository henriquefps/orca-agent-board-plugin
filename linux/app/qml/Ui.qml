pragma Singleton
import QtQuick
import AgentBoard.Native

// The window's own state (the keyboard selection, the chat being renamed), the intents that wait for a reply, and
// opening an agent (raising Orca when the engine says so).
QtObject {
    id: ui
    property string selected: ""
    property string renaming: ""
    property var registry: ({})
    property var pending: ({})
    signal editProfiles()
    signal scrollTo(Item item)
    signal localToast(string text, string tone)

    /// Copies `text` and says what was copied ("Copied workspace path").
    function copy(text, what) {
        Desktop.copy(text)
        localToast(S.t("Copied %@", [what]), "success")
    }

    function register(stop, item) { if (stop) registry[stop] = item }
    function unregister(stop, item) { if (stop && registry[stop] === item) delete registry[stop] }

    /// Sends an intent; `cb(ok, result, error)` gets its reply.
    function request(type, params, cb) {
        const id = Board.send(type, params || {})
        if (cb) pending[id] = cb
        return id
    }

    function openAgent(workspaceId, agentId) {
        const p = {workspaceId: workspaceId}
        if (agentId) p.agentId = agentId
        request("agent.open", p, (ok, r) => { if (ok && r.activate) Desktop.raiseOrca() })
    }

    function select(stop) {
        selected = stop
        const it = registry[stop]
        if (it) scrollTo(it)
    }

    property Connections replies: Connections {
        target: Board
        function onReplied(id, ok, result, error) {
            const cb = ui.pending[id]
            if (!cb) return
            delete ui.pending[id]
            cb(ok, result, error)
        }
    }
}
