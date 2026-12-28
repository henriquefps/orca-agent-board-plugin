import Foundation

// Runs a bot's own program for its page (docs/bot-apps.md, "Requests"): a fixed command, never through a shell, in the bot's
// home, with the environment of a login and nothing of the engine's, whose own holds keys. Its input is written before it
// starts and its output is capped; at the end, or when its time is over, it goes with every process it started.

enum BotProgram {
    enum Failure: String, Error { case missing, unstartable, timeout, flood, exit }
    static let maxInput = 16_000, grace: TimeInterval = 1

    /// What a login gives a program, whatever the engine was started with.
    static var environment: [String: String] {
        let user = getpwuid(getuid())
        func text(_ p: UnsafeMutablePointer<CChar>?) -> String? { p.map { String(cString: $0) } }
        let home = text(user?.pointee.pw_dir) ?? NSHomeDirectory(), name = text(user?.pointee.pw_name) ?? ""
        var env = ["HOME": home, "USER": name, "LOGNAME": name, "SHELL": text(user?.pointee.pw_shell) ?? "/bin/sh",
                   "PATH": ["\(home)/.local/bin", "\(home)/bin", "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"].joined(separator: ":")]
        for k in ["LANG", "LC_ALL", "TZ", "TMPDIR"] { env[k] = ProcessInfo.processInfo.environment[k] }
        return env
    }

    /// What it wrote to its output, when it ended well.
    static func run(_ command: [String], home: String, input: Data, maxOutput: Int, seconds: TimeInterval) async -> Result<Data, Failure> {
        await withCheckedContinuation { done in DispatchQueue.global().async { done.resume(returning: wait(command, home, input, maxOutput, seconds)) } }
    }

    private static func wait(_ command: [String], _ home: String, _ input: Data, _ maxOutput: Int, _ seconds: TimeInterval) -> Result<Data, Failure> {
        let env = environment
        guard let first = command.first, let path = first.contains("/") ? "\(home)/\(first)"
            : env["PATH"]!.split(separator: ":").map({ "\($0)/\(first)" }).first(where: { (p: String) in access(p, X_OK) == 0 }) else { return .failure(.missing) }
        guard access(path, F_OK) == 0 else { return .failure(.missing) }
        var stdin: [Int32] = [-1, -1], stdout: [Int32] = [-1, -1]
        defer { for fd in stdin + stdout where fd >= 0 { close(fd) } }
        guard pipe(&stdin) == 0, pipe(&stdout) == 0 else { return .failure(.unstartable) }
        for fd in stdin + stdout { _ = fcntl(fd, F_SETFD, FD_CLOEXEC) }
        for fd in [stdin[1], stdout[0]] { _ = fcntl(fd, F_SETFL, O_NONBLOCK) }
        // Whole before it starts, as a pipe holds more than `maxInput`: a program that does not read it can't block or signal the engine.
        guard input.withUnsafeBytes({ write(stdin[1], $0.baseAddress, $0.count) }) == input.count else { return .failure(.unstartable) }
        close(stdin[1]); stdin[1] = -1
        guard let pid = spawn(path, command, env, home, stdin[0], stdout[1]) else { return .failure(.unstartable) }
        close(stdout[1]); stdout[1] = -1

        var out = Data(), buffer = [UInt8](repeating: 0, count: 64 * 1024), failure: Failure?
        /// Takes what is there; false once it is too much.
        func drain() -> Bool {
            while true {
                let n = read(stdout[0], &buffer, buffer.count)
                if n <= 0 { return true }
                out.append(contentsOf: buffer[0..<n])
                if out.count > maxOutput { return false }
            }
        }
        let end = Date().addingTimeInterval(seconds)
        while !ended(pid) {
            if !drain() { failure = .flood } else if Date() > end { failure = .timeout }
            if failure != nil {
                kill(-pid, SIGTERM)
                let last = Date().addingTimeInterval(grace)
                while !ended(pid), Date() < last { usleep(20_000) }
                break
            }
            var p = pollfd(fd: stdout[0], events: Int16(POLLIN), revents: 0)
            _ = poll(&p, 1, 20)
            if p.revents & Int16(POLLHUP) != 0 { usleep(5_000) } // closed its output and still runs
        }
        // Before it is reaped, so the group's number is still its own: whatever it left running goes too.
        kill(-pid, SIGKILL)
        var status: Int32 = 0
        while waitpid(pid, &status, 0) < 0, errno == EINTR {}
        if let failure { return .failure(failure) }
        if !drain() { return .failure(.flood) }
        return status == 0 ? .success(out) : .failure(.exit)
    }

    /// Whether it ended, without reaping it.
    private static func ended(_ pid: pid_t) -> Bool {
        var info = siginfo_t()
        return waitid(P_PID, id_t(pid), &info, WEXITED | WNOHANG | WNOWAIT) != 0 || info.si_signo != 0
    }

    /// In a process group of its own, with these three files and no other of the engine's.
    private static func spawn(_ path: String, _ command: [String], _ env: [String: String], _ home: String, _ input: Int32, _ output: Int32) -> pid_t? {
        #if canImport(Darwin)
        var files: posix_spawn_file_actions_t?, attr: posix_spawnattr_t?
        #else
        var files = posix_spawn_file_actions_t(), attr = posix_spawnattr_t()
        #endif
        posix_spawn_file_actions_init(&files); posix_spawnattr_init(&attr)
        defer { posix_spawn_file_actions_destroy(&files); posix_spawnattr_destroy(&attr) }
        posix_spawn_file_actions_addchdir_np(&files, home)
        posix_spawn_file_actions_adddup2(&files, input, 0)
        posix_spawn_file_actions_adddup2(&files, output, 1)
        posix_spawn_file_actions_addopen(&files, 2, "/dev/null", O_WRONLY, 0)
        var flags = POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK
        #if canImport(Darwin)
        flags |= POSIX_SPAWN_CLOEXEC_DEFAULT
        #else
        posix_spawn_file_actions_addclosefrom_np(&files, 3)
        #endif
        // The signals as a login has them: a server ignores some.
        var none = sigset_t(), all = sigset_t()
        sigemptyset(&none); sigfillset(&all); sigdelset(&all, SIGKILL); sigdelset(&all, SIGSTOP)
        posix_spawnattr_setsigmask(&attr, &none); posix_spawnattr_setsigdefault(&attr, &all)
        posix_spawnattr_setpgroup(&attr, 0)
        posix_spawnattr_setflags(&attr, Int16(flags))
        var argv = command.map { strdup($0) } + [nil], envp = env.map { strdup("\($0)=\($1)") } + [nil], pid: pid_t = 0
        defer { for p in argv + envp { free(p) } }
        return posix_spawn(&pid, path, &files, &attr, &argv, &envp) == 0 ? pid : nil
    }
}
