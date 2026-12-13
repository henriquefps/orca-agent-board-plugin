import Foundation
import AgentBoardCore
import AgentBoardLink

/// The parity guard (`AGENTBOARD_PARITY=1`, a debug switch): after a cycle in which OrcaLink read some hosts, it
/// reads those hosts both ways at the same moment (OrcaLink and the CLI, in parallel), builds the whole board's
/// snapshot each way through the same model code, and compares them field by field. A difference is logged only
/// when a second pair of reads shows it too (an agent changing between two reads is not a difference). The log
/// holds counts, field names, host labels, id prefixes and redacted text (length and hash), never chat text.
extension BoardStore {
    func runParity(_ run: CliRunner, _ fr: HostRead) {
        setParityBusy(true)
        let links = self.links
        let floating = prefs.floatingChats
        let hosts = fr.hosts
        let linkHosts = Set(fr.linkHosts)
        let others = fr.data.filter { !linkHosts.contains($0.host.label) }
        Task.detached {
            let t0 = Date()
            let report = await Self.parityCheck(run, links: links, hosts: hosts, linkHosts: linkHosts, others: others, floating: floating)
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            ParityLog.write(report, hosts: hosts.map(\.label).filter(linkHosts.contains), ms: ms)
            await MainActor.run { BoardStore.shared.setParityBusy(false) }
        }
    }

    nonisolated static func parityCheck(_ run: CliRunner, links: LinkManager, hosts: [CliHost], linkHosts: Set<String>,
                                        others: [CliHostData], floating: Bool) async -> ParityReport {
        let first = await parityOnce(run, links: links, hosts: hosts, linkHosts: linkHosts, others: others, floating: floating)
        if first.clean { return first }
        let second = await parityOnce(run, links: links, hosts: hosts, linkHosts: linkHosts, others: others, floating: floating)
        return first.persisting(in: second)
    }

    nonisolated static func parityOnce(_ run: CliRunner, links: LinkManager, hosts: [CliHost], linkHosts: Set<String>,
                                       others: [CliHostData], floating: Bool) async -> ParityReport {
        let targets = hosts.filter { linkHosts.contains($0.label) }
        let withFloating = floating && linkHosts.contains(LOCAL_HOST)
        async let cliSide: [String: CliHostData] = withTaskGroup(of: (String, CliHostData).self) { g in
            for h in targets { g.addTask { (h.label, await BoardRead.cliRead(run, h, cached: nil, freshRepos: true).data) } }
            var out: [String: CliHostData] = [:]
            for await (k, d) in g { out[k] = d }
            return out
        }
        async let linkSide: [String: CliHostData] = withTaskGroup(of: (String, CliHostData).self) { g in
            for h in targets {
                g.addTask {
                    let r = await links.read(label: h.label)
                    var d = r.data ?? CliHostData(host: h, error: r.error ?? "OrcaLink read failed")
                    d.host = h
                    return (h.label, d)
                }
            }
            var out: [String: CliHostData] = [:]
            for await (k, d) in g { out[k] = d }
            return out
        }
        async let cliFloat: BoardWorkspace? = withFloating ? BoardRead.cliFloating(run) : nil
        async let linkFloat: (ok: Bool, ws: BoardWorkspace?) = withFloating ? links.floating() : (false, nil)
        let (c, l, cf, lf) = await (cliSide, linkSide, cliFloat, linkFloat)
        func board(_ side: [String: CliHostData]) -> [CliHostData] {
            hosts.compactMap { h in side[h.label] ?? others.first { $0.host.label == h.label } }
        }
        let a = snapshotFromCli(board(c), extra: cf.map { [$0] } ?? [])
        let b = snapshotFromCli(board(l), extra: (lf.ok ? lf.ws : cf).map { [$0] } ?? [])
        return SnapshotDiff.compare(cli: a, link: b)
    }

    func setParityBusy(_ on: Bool) { parityRunning = on }
}

/// Plain-text logs in `~/Library/Logs/Agent Board/` (the unified log hides an app's NSLog text as <private>).
/// Only host labels, states, counts and timings: never tokens, pairing codes, chat text or addresses.
enum FileLog {
    static let dir: URL = {
        let d = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Agent Board", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    static func append(_ text: String, to name: String) {
        let url = dir.appendingPathComponent(name)
        // Kept small: a log over 2 MB starts again.
        if let size = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int, size > 2_000_000 {
            try? FileManager.default.removeItem(at: url)
        }
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile(); h.write(Data(text.utf8)); try? h.close()
        } else {
            try? Data(text.utf8).write(to: url)
        }
    }
}

/// Connection events: a host's OrcaLink state, pushed-change latency, pairing results.
enum BoardLog {
    static func stamp() -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: Date())
    }
    static func note(_ line: String) {
        NSLog("agent-board: %@", line)
        FileLog.append("\(stamp()) \(line)\n", to: "agent-board.log")
    }
}

/// `~/Library/Logs/Agent Board/parity.log`. Redacted by construction (see ParityReport).
enum ParityLog {

    static func write(_ r: ParityReport, hosts: [String], ms: Int) {
        let stamp = ISO8601DateFormatter().string(from: Date())
        var lines = ["\(stamp) parity \(r.clean ? "clean" : "DIFFERENT") hosts=\(hosts.joined(separator: ",")) (\(ms) ms): " + (r.lines.first ?? "")]
        if !r.clean { lines += r.lines.dropFirst().map { "\(stamp)   \($0)" } }
        NSLog("agent-board: %@", lines[0])
        FileLog.append(lines.joined(separator: "\n") + "\n", to: "parity.log")
    }
}
