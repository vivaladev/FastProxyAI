import CursorFastProxyCore
import Foundation

/// One launchd job owns both processes. When either exits, restart the pair.
enum SSHAgent {
    enum AgentError: Error { case portBusy, disconnected }

    static func run(_ credentials: ZshrcSettings.Credentials, config: URL, prefix: String,
                    port: Int = Transport.socksPort) throws {
        let stop = DispatchSemaphore(value: 0)
        let term = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .global())
        term.setEventHandler { stop.signal() }
        signal(SIGTERM, SIG_IGN)
        term.resume()
        defer { term.cancel() }

        func listening() throws -> Bool {
            let probe = Process()
            probe.executableURL = URL(fileURLWithPath: "/usr/bin/nc")
            probe.arguments = ["-z", "-G", "1", ProxyCanon.listenHost, String(port)]
            probe.standardError = FileHandle.nullDevice
            try probe.run()
            probe.waitUntilExit()
            return probe.terminationStatus == 0
        }

        func shutdown(_ process: Process) {
            if process.isRunning { process.terminate() }
            process.waitUntilExit()
        }

        guard try !listening() else { throw AgentError.portBusy }
        let ssh = Process()
        let input = Pipe()
        ssh.executableURL = URL(fileURLWithPath: prefix + "/bin/sshpass")
        ssh.standardInput = input
        ssh.standardError = FileHandle.nullDevice
        ssh.arguments = ["-d", "0", "/usr/bin/ssh", "-F", "/dev/null", "-N", "-T", "-n",
                         "-D", "127.0.0.1:\(port)", "-o", "ExitOnForwardFailure=yes",
                         "-o", "StrictHostKeyChecking=accept-new", "-o", "UpdateHostKeys=no",
                         "-o", "PreferredAuthentications=password", "-o", "PubkeyAuthentication=no",
                         "-o", "NumberOfPasswordPrompts=1", "-o", "ConnectTimeout=12",
                         "-o", "ServerAliveInterval=15", "-o", "ServerAliveCountMax=2",
                         "-l", credentials.user, "--", credentials.ip]
        ssh.terminationHandler = { _ in stop.signal() }
        try ssh.run()
        defer { shutdown(ssh) }
        try input.fileHandleForWriting.write(contentsOf: Data((credentials.password + "\n").utf8))
        try input.fileHandleForWriting.close()
        // Stop launchd retries after a rejected password or host key.
        func disconnected() throws {
            if !ssh.isRunning && [5, 6, 7].contains(ssh.terminationStatus) { return }
            throw AgentError.disconnected
        }
        for _ in 0..<70 {
            if stop.wait(timeout: .now() + 0.2) == .success { return try disconnected() }
            if try listening() { break }
        }
        guard try listening(), ssh.isRunning else { return try disconnected() }
        let box = Process()
        box.executableURL = URL(fileURLWithPath: prefix + "/bin/sing-box")
        box.arguments = ["run", "-c", config.path]
        box.terminationHandler = { _ in stop.signal() }
        try box.run()
        defer { shutdown(box) }
        stop.wait()
        try disconnected()
    }
}
