import AgentBoardCore
import Foundation

/// The board's read cycle (`BoardRead.fetch`) over any `LinkReading`: the environment list becomes link targets,
/// and a host read through the CLI counts as degraded when its link should be up (`linkDownForHealth`).
public final class BoardLinkAdapter: BoardLinkReads, @unchecked Sendable {
    public let links: LinkReading
    public init(_ links: LinkReading) { self.links = links }
    public var anyConnected: Bool { links.anyConnected }
    public func sync(environments: JSON) { links.sync(LinkTarget.targets(environments)) }
    public func read(label: String) async -> (data: CliHostData?, linkDown: Bool, error: String?) {
        let r = await links.read(label: label)
        return (r.data, linkDownForHealth(r.source), r.error)
    }
    public func downReason(label: String) -> String? { links.downReason(label: label) }
    public func floating() async -> (ok: Bool, ws: BoardWorkspace?) { await links.floating() }
}
