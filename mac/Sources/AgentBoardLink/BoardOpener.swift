import AgentBoardCore
import Foundation

/// The calls `openAgent` makes, in both apps: `terminal.reveal` and this computer's chat tabs over its runtime
/// socket, a paired server's chat tab over its OrcaLink, `worktree activate` through the CLI of the last read.
public struct BoardOpener: OrcaOpening {
    public let client: RevealClient
    public let links: LinkManager
    public let runner: CliRunner?

    public init(client: RevealClient, links: LinkManager, runner: CliRunner?) {
        self.client = client; self.links = links; self.runner = runner
    }

    public func reveal(_ target: RevealTarget) async -> RevealOutcome { await client.reveal(target) }

    public func selectTab(_ req: ChatTabRequest, in w: BoardWorkspace) async -> TabSelectOutcome {
        if w.env == "local" { return await client.selectTab(req) }
        if let st = links.status(label: w.host), st.phase == .connected, st.serverLayout { return .windowPicksTab }
        do {
            _ = try await links.call(label: w.host, ChatTabRequest.method, params: req.params)
            return .selected
        } catch LinkManager.RenameError.notConnected {
            return .failed(code: "not_connected", message: "\(w.host) is not connected over OrcaLink")
        } catch {
            return .failed(code: "error", message: HostLink.short(error))
        }
    }

    public func readChats(_ req: ChatReadRequest, in w: BoardWorkspace) async -> String? {
        if w.env == "local" { return await client.call(ChatReadRequest.method, params: req.params) }
        do {
            let j = try await links.call(label: w.host, ChatReadRequest.method, params: req.params)
            return j["applied"].raw as? Bool == false ? "\(w.host) did not apply it" : nil
        } catch LinkManager.RenameError.notConnected {
            return L("%@ is not connected over OrcaLink", w.host)
        } catch {
            return HostLink.short(error)
        }
    }

    public func activateWorktree(env: String, selector: String) async -> Bool {
        guard let run = runner else { return false }
        return await run.run(["worktree", "activate", "--environment", env, "--worktree", selector]).error == nil
    }
}
