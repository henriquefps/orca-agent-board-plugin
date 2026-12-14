import AgentBoardCore
import Foundation
import OrcaLink

/// `agentboard-link`: a probe for OrcaLink against real hosts. Read-only towards chats except `chat`, which drives a throwaway one; never prints a token.
@main
struct Probe {
    static let usage = """
    agentboard-link: probe Orca's pairing protocol natively (OrcaLink)

      pair [<code>|-] --name <host>     pair from an `orca pair` access link (stdin when <code> is - or absent)
      board-pair <local|environment> [--ssh <login>]
                                        pair a board host the way the app does (PairingRunner, account board:<key>)
      hosts                             list paired hosts in the Keychain (no secrets)
      forget <host>                     delete a host's Keychain item (revoke it on the host with `orca pair revoke`)
      status <host>                     connect, show handshake, cipher and capabilities
      watch <host> [--seconds N]        stream agentSession.subscribeStatus (redacted)
      suggestion <host> <session> [--seconds N]
                                        subscribe with promptSuggestions; print the suggestion when it arrives
      snapshot <host> [--json]          worktree.ps + repo.list over OrcaLink, as the board would read them
      parity <host>... [--json]         compare the CLI path with OrcaLink, field by field
      floating <host>                   floating-workspace chats: status stream against the session store
      stream <host> <method> [--params J] [--seconds N]
                                        any stream, as frame types and field names only
      raw <host> <method> [--params J]  one request's raw result (local use: includes chat text)
      chat <host> create|send|cancel|approve|answer|option|upload|capture …
                                        drive a throwaway structured chat (local use: includes chat text)

    Credentials live in the Keychain (service dev.hfps.agent-board.link; on Linux the Secret Service). Set ORCALINK_DEBUG=1 for frame stats.
    """

    static func main() async {
        var args = Array(CommandLine.arguments.dropFirst())
        guard !args.isEmpty, !["-h", "--help", "help"].contains(args[0]) else {
            print(usage)
            exit(args.isEmpty ? 2 : 0)
        }
        let cmd = args.removeFirst()
        let opts = Options(args)
        do {
            switch cmd {
            case "pair": try await Commands.pair(opts)
            case "board-pair": try await Commands.boardPair(opts)
            case "hosts": try Commands.hosts()
            case "forget": try Commands.forget(opts)
            case "status": try await Commands.status(opts)
            case "watch": try await Commands.watch(opts)
            case "suggestion": try await Commands.suggestion(opts)
            case "snapshot": try await Commands.snapshot(opts)
            case "parity": try await Parity.run(opts)
            case "floating": try await Commands.floating(opts)
            case "stream": try await Commands.stream(opts)
            case "raw": try await Commands.raw(opts)
            case "chat": try await Commands.chat(opts)
            default:
                FileHandle.standardError.write(Data("unknown command \(cmd)\n\n\(usage)\n".utf8))
                exit(2)
            }
            exit(0)
        } catch {
            Out.err("error: \(error)")
            exit(1)
        }
    }
}

/// Positional arguments plus `--flag value` / `--switch`.
struct Options {
    var positional: [String] = []
    var flags: [String: String] = [:]
    static let switches: Set<String> = ["json", "verbose"]

    init(_ args: [String]) {
        var i = 0
        while i < args.count {
            let a = args[i]
            if a.hasPrefix("--") {
                let key = String(a.dropFirst(2))
                if let eq = key.firstIndex(of: "=") {
                    flags[String(key[..<eq])] = String(key[key.index(after: eq)...])
                } else if Self.switches.contains(key) || i + 1 >= args.count {
                    flags[key] = "true"
                } else {
                    flags[key] = args[i + 1]
                    i += 1
                }
            } else {
                positional.append(a)
            }
            i += 1
        }
    }

    func flag(_ k: String) -> String? { flags[k] }
    func on(_ k: String) -> Bool { flags[k] == "true" }
    func double(_ k: String, _ d: Double) -> Double { flags[k].flatMap(Double.init) ?? d }
    func arg(_ i: Int, _ what: String) throws -> String {
        guard i < positional.count else { throw ProbeError.usage("missing \(what)") }
        return positional[i]
    }
}

enum ProbeError: Error, CustomStringConvertible {
    case usage(String)
    case failed(String)
    var description: String {
        switch self {
        case .usage(let s): return "\(s) (see --help)"
        case .failed(let s): return s
        }
    }
}

/// All output goes through here so any secret loaded in this process is scrubbed from it.
enum Out {
    nonisolated(unsafe) static var secrets: [String] = []
    static let started = Date()

    static func line(_ s: String) {
        print(Redact.scrub(s, secrets: secrets))
        fflush(stdout)
    }

    static func err(_ s: String) {
        FileHandle.standardError.write(Data((Redact.scrub(s, secrets: secrets) + "\n").utf8))
    }

    static func elapsed(since t: Date = started) -> String { String(format: "+%6.2fs", Date().timeIntervalSince(t)) }

    static func json(_ o: Any) {
        let data = (try? JSONSerialization.data(withJSONObject: o, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])) ?? Data()
        line(String(decoding: data, as: UTF8.self))
    }

    static var debug: Bool { ProcessInfo.processInfo.environment["ORCALINK_DEBUG"] == "1" }
}
