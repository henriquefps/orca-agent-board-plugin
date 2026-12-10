import Foundation
@testable import AgentBoardCore

let NOW: Int64 = 1_800_000_000_000
let MIN: Int64 = 60_000

func json(_ s: String) -> JSON { JSON.parse(Data(s.utf8))! }

func chat(_ id: String, state: String = "done", title: String, updated: Int64) -> String {
    """
    {"paneKey":"structured-agent-session-\(id):leaf-\(id)","address":"orca_session_id:\(id)","orcaSessionId":"\(id)",
     "agentType":"claude","state":"\(state)","conversationName":"\(title)","updatedAt":\(updated),"children":[]}
    """
}

func fixtureSnapshot() -> BoardSnapshot { demoSnapshot(now: NOW) }

func ws(_ s: BoardSnapshot, _ name: String) -> BoardWorkspace { s.workspaces.first { $0.name == name }! }
