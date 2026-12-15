import Foundation
import Testing
@testable import AgentBoardCore
@testable import AgentBoardLink
import OrcaLink

@Suite struct PairingRunnerTests {
    static let local = LinkTarget(key: "local", host: CliHost(env: "local", label: LOCAL_HOST), environment: .local, address: "127.0.0.1")
    static let cachy = LinkTarget(key: "e1", host: CliHost(env: "CachyOS", label: "CachyOS", id: "e1"), environment: .init(id: "e1", name: "CachyOS"),
                                  runtimeId: "r1", address: "10.0.0.2")
    static let forbidden = Data(#"{"ok":false,"error":{"code":"forbidden","message":"Run this command in a shell on the server as the user running Orca. An SSH shell works."}}"#.utf8)
    static let devices = #"{"ok":true,"result":{"devices":[{"deviceId":"d-1","name":"Runtime 12/11/2026","scope":"runtime"}]}}"#

    final class Calls: @unchecked Sendable {
        let lock = NSLock()
        var cli: [[String]] = [], ssh: [[String]] = []
    }

    @Test func localRunsTheLocalCli() async throws {
        let calls = Calls()
        let r = PairingRunner(cli: { a in calls.lock.withLock { calls.cli.append(a) }; return CliRaw(stdout: Data(Self.devices.utf8), stderr: Data(), timedOut: false) },
                              ssh: { _ in Issue.record("no ssh for this Mac"); return ShellResult(status: 1, stdout: "", stderr: "") })
        let d = try await r.devices(on: Self.local, sshLogin: "x@y")
        #expect(d.map(\.id) == ["d-1"])
        #expect(calls.cli == [["pair", "devices"]])
    }

    @Test func aServerThatRefusesEnvironmentIsAskedOverSSH() async throws {
        let calls = Calls()
        let r = PairingRunner(cli: { a in calls.lock.withLock { calls.cli.append(a) }; return CliRaw(stdout: Self.forbidden, stderr: Data(), timedOut: false) },
                              ssh: { a in
                                  calls.lock.withLock { calls.ssh.append(a) }
                                  if a.last == "echo %OS%" { return ShellResult(status: 0, stdout: "%OS%\n", stderr: "") }
                                  return ShellResult(status: 0, stdout: Self.devices, stderr: "")
                              })
        let d = try await r.devices(on: Self.cachy, sshLogin: "dev@10.0.0.2")
        #expect(d.first?.name == "Runtime 12/11/2026")
        #expect(calls.cli == [["pair", "devices", "--environment", "CachyOS"]])
        #expect(calls.ssh.count == 2 && calls.ssh[1].contains("dev@10.0.0.2"))
        let cmd = calls.ssh[1].last!
        #expect(cmd.hasPrefix("sh -c ") && cmd.hasSuffix(" orca pair devices --json"))
        #expect(cmd.contains("linux-orca-cli-shim/orca") && !cmd.contains("; orca "))
    }

    @Test func windowsServersRunOrcaFromThePath() async throws {
        let calls = Calls()
        let r = PairingRunner(cli: { _ in CliRaw(stdout: Self.forbidden, stderr: Data(), timedOut: false) },
                              ssh: { a in
                                  calls.lock.withLock { calls.ssh.append(a) }
                                  if a.last == "echo %OS%" { return ShellResult(status: 0, stdout: "Windows_NT\r\n", stderr: "") }
                                  return ShellResult(status: 0, stdout: #"{"ok":true,"result":{"revoked":true}}"#, stderr: "")
                              })
        try await r.revoke("cba710fa", on: Self.cachy, sshLogin: "user@win")
        #expect(calls.ssh.last?.last == "orca pair revoke cba710fa --json")
    }

    @Test func anOfferComesFromTheMachineOverSSH() async throws {
        let calls = Calls()
        let r = PairingRunner(cli: { _ in Issue.record("no local CLI"); return CliRaw(stdout: Data(), stderr: Data(), timedOut: false) },
                              ssh: { a in
                                  calls.lock.withLock { calls.ssh.append(a) }
                                  if a.last == "echo %OS%" { return ShellResult(status: 0, stdout: "Windows_NT\r\n", stderr: "") }
                                  return ShellResult(status: 0, stdout: #"{"ok":true,"result":{"link":"orca://pair?code=abc"}}"#, stderr: "")
                              })
        let link = try await r.offer(sshLogin: "henrique@100.104.128.114", address: "100.104.128.114")
        #expect(link == "orca://pair?code=abc")
        #expect(calls.ssh.last?.last == "orca pair --address 100.104.128.114 --json")
        #expect(PairingRunner.hostOf(login: "henrique@100.104.128.114") == "100.104.128.114")
    }

    @Test func noSSHLoginSaysWhatToDo() async {
        let r = PairingRunner(cli: { _ in CliRaw(stdout: Self.forbidden, stderr: Data(), timedOut: false) },
                              ssh: { _ in ShellResult(status: 0, stdout: "", stderr: "") })
        do {
            _ = try await r.devices(on: Self.cachy, sshLogin: "  ")
            Issue.record("expected a failure")
        } catch let e as PairingRunner.Failure {
            guard case .needsSSH = e else { Issue.record("\(e)"); return }
            #expect(e.description.contains("SSH login"))
        } catch { Issue.record("\(error)") }
    }

    @Test func sshFailureIsReported() async {
        let r = PairingRunner(cli: { _ in CliRaw(stdout: Self.forbidden, stderr: Data(), timedOut: false) },
                              ssh: { _ in ShellResult(status: 255, stdout: "", stderr: "Permission denied (publickey).") })
        await #expect(throws: PairingRunner.Failure.ssh("SSH to me@host failed: Permission denied (publickey).")) {
            _ = try await r.devices(on: Self.cachy, sshLogin: "me@host")
        }
    }

    @Test func aPairAnswerWithoutALinkIsRefusedWithoutEchoingIt() async {
        let r = PairingRunner(cli: { _ in CliRaw(stdout: Data(#"{"ok":false,"error":{"code":"x","message":"no offer orca://pair?code=SECRETSECRET"}}"#.utf8), stderr: Data(), timedOut: false) },
                              ssh: { _ in ShellResult(status: 1, stdout: "", stderr: "") })
        do {
            _ = try await r.pair(Self.local, sshLogin: nil, store: CredentialStore(service: "dev.hfps.agent-board.link.tests.unused"))
            Issue.record("expected a failure")
        } catch {
            #expect(!String(describing: error).contains("SECRET"))
        }
    }

    @Test func linkExtractionAndScrubbing() {
        let out = Data(#"{"id":"1","ok":true,"result":{"available":true,"pairingUrl":"orca://pair?code=abc","webClientUrl":"https://x/#orca://nope","endpoint":"ws://h:1"}}"#.utf8)
        #expect(PairingRunner.extractLink(out) == "orca://pair?code=abc")
        #expect(PairingRunner.extractLink(Data("not json".utf8)) == nil)
        let s = PairingRunner.scrub("failed for orca://pair?code=eyJ2IjoyfQ and token \(String(repeating: "a", count: 64)) end")
        #expect(s == "failed for orca://pair… and token … end")
    }

    @Test func remoteCommandQuoting() {
        #expect(PairingRunner.remoteCommand(["pair", "--address", "10.0.0.2", "--json"], windows: true) == "orca pair --address 10.0.0.2 --json")
        let unix = PairingRunner.remoteCommand(["pair", "revoke", "it's"], windows: false)
        #expect(unix.hasSuffix(#" orca pair revoke 'it'\''s'"#))
    }

    @Test func remoteCommandTriesTheAppBundleBeforeUsrLocalBin() {
        let cmd = PairingRunner.remoteCommand(["pair", "--json"], windows: false)
        let order = PairingRunner.remoteCandidates.map { cmd.range(of: $0)?.lowerBound }
        #expect(order.allSatisfy { $0 != nil }, "every candidate is in the command")
        #expect(order.compactMap { $0 } == order.compactMap { $0 }.sorted(), "tried in the listed order")
        #expect(PairingRunner.remoteCandidates.firstIndex(of: "/Applications/Orca.app/Contents/Resources/bin/orca")!
                < PairingRunner.remoteCandidates.firstIndex(of: "/usr/local/bin/orca")!)
        #expect(PairingRunner.remoteCandidates.last == "/usr/local/bin/orca")
    }

    /// A candidate that is executable but cannot run (the Mac's root-only /usr/local/bin/orca symlink) is skipped.
    @Test func remoteCommandSkipsACandidateThatCannotRun() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pairing-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        func script(_ name: String, _ body: String) throws -> String {
            let p = dir.appendingPathComponent(name).path
            try ("#!/bin/sh\n" + body).write(toFile: p, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: p)
            return p
        }
        let broken = try script("broken", "echo 'Unable to determine Orca.app path from symlink' >&2; exit 1\n")
        let good = try script("good", "[ \"$1\" = --version ] && exit 0; echo \"ran $*\"\n")
        let missing = dir.appendingPathComponent("missing").path
        func run(_ cands: [String]) -> ShellResult {
            Shell.run("/bin/sh", ["-c", PairingRunner.remoteCommand(["pair", "--json"], windows: false, candidates: cands)], timeout: 10)
        }
        let ok = run([missing, broken, good])
        #expect(ok.status == 0 && ok.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "ran pair --json")
        let none = run([missing, broken])
        #expect(none.status == 127 && none.stdout.isEmpty)
        #expect(none.stderr.contains("cannot run: Unable to determine Orca.app path from symlink"), "\(none.stderr)")
        #expect(PairingRunner.noLinkReason(stdout: none.stdout, stderr: none.stderr, status: none.status).contains("Unable to determine"))
        #expect(PairingRunner.noLinkReason(stdout: "", stderr: "", status: 1) == "no output (exit status 1)")
        #expect(PairingRunner.noLinkReason(stdout: "", stderr: "bad orca://pair?code=secret", status: 1) == "bad orca://pair…")
    }

    @Test func targetsFromTheEnvironmentList() {
        let j = JSON.parse(Data(#"{"environments":[{"id":"e1","name":"CachyOS","runtimeId":"r1","preferredEndpointId":"p","endpoints":[{"id":"p","endpoint":"ws://100.1.2.3:6768"}]},{"id":"local","name":"local"}]}"#.utf8))!
        let t = LinkTarget.targets(j)
        #expect(t.map(\.key) == ["local", "e1"])
        #expect(t[0].isLocal && t[0].address == "127.0.0.1" && t[0].account == "board:local" && t[0].runtimeId == nil)
        #expect(t[1].account == "board:e1" && t[1].address == "100.1.2.3" && t[1].runtimeId == "r1")
        #expect(t[1].environment == .init(id: "e1", name: "CachyOS") && t[1].host.label == "CachyOS")
    }
}

/// A real `HostLink` against an endpoint nothing listens on: it dials, fails, backs off and dials again, and goes
/// quiet when the credential is gone. Uses a throwaway Keychain service (skip with ORCALINK_SKIP_KEYCHAIN_TESTS=1).
@Suite struct HostLinkTests {
    final class Events: @unchecked Sendable {
        let lock = NSLock()
        var all: [HostLinkEvent] = []
        func add(_ e: HostLinkEvent) { lock.withLock { all.append(e) } }
        var phases: [LinkPhase] { lock.withLock { all.compactMap { if case .phase(let p) = $0 { p } else { nil } } } }
    }

    static func target() -> LinkTarget {
        LinkTarget(key: "t1", host: CliHost(env: "Nowhere", label: "Nowhere", id: "t1"), environment: .init(id: "t1", name: "Nowhere"))
    }

    @Test func unpairedWithoutACredential() async {
        let store = CredentialStore(service: "dev.hfps.agent-board.link.tests.\(UUID().uuidString)")
        let ev = Events()
        let l = HostLink(target: Self.target(), store: store) { _, e in ev.add(e) }
        await l.start()
        let phase = await l.phase, src = await l.source
        #expect(phase == .unpaired && src == .cli(.notPaired))
        await #expect(throws: LinkReadError.notConnected) { _ = try await l.read(localInstallationId: nil) }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["ORCALINK_SKIP_KEYCHAIN_TESTS"] != "1"))
    func backsOffAgainstADeadEndpoint() async throws {
        let store = CredentialStore(service: "dev.hfps.agent-board.link.tests.\(UUID().uuidString)")
        let t = Self.target()
        try store.save(HostCredential(name: t.account, endpoint: "ws://127.0.0.1:9", hostPublicKeyB64: Data(repeating: 7, count: 32).base64EncodedString(),
                                      deviceToken: "not-a-real-token"))
        defer { try? store.delete(t.account) }
        let ev = Events()
        var opts = OrcaLinkConnection.Options()
        opts.connectTimeout = 1
        let l = HostLink(target: t, store: store, options: opts, backoff: Backoff(baseMs: 100, maxMs: 400, jitter: 0)) { _, e in ev.add(e) }
        await l.start()
        for _ in 0..<300 where ev.phases.filter({ if case .waiting = $0 { true } else { false } }).count < 3 {
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        let waits = ev.phases.compactMap { p -> Int? in if case .waiting(_, let ms, _) = p { ms } else { nil } }
        #expect(Array(waits.prefix(3)) == [100, 200, 400])
        #expect(ev.phases.first == .connecting(attempt: 1) && ev.phases.contains(.connecting(attempt: 2)))
        let src = await l.source
        #expect(src == .cli(.reconnecting) || src == .cli(.connecting))
        await l.forget()
        #expect(await l.phase == .unpaired)
        let n = ev.phases.count
        try await Task.sleep(nanoseconds: 600_000_000)
        #expect(ev.phases.count == n, "no dialling after the credential is gone")
        await l.stop()
    }
}
