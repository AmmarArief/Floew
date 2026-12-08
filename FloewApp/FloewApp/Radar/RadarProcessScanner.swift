import AppKit
import FloewCore
import Foundation

/// On-demand scanner for Radar's Agents & Builds tab.
///
/// Everything is spawned lazily: `ps` first, `lsof` only when at least one
/// process matched an agent/build pattern, and Herdr only when enabled. Every
/// child process is bounded by a strict timeout and drained through pipes so
/// `Process` can never block the scan.
final class RadarProcessScanner {
    /// Runs the full Agents & Builds pipeline off the main thread.
    func scanAgents(
        customPatterns: [String],
        enableHerdr: Bool
    ) async -> (agents: [RadarAgentEntry], herdrAvailable: Bool) {
        await Task.detached(priority: .userInitiated) {
            RadarProcessRuntime.scan(
                customPatterns: customPatterns,
                enableHerdr: enableHerdr
            )
        }.value
    }

    /// Focuses the matching Herdr pane when available, otherwise opens the
    /// agent's working directory in the preferred terminal.
    @MainActor
    func jumpToAgent(_ agent: RadarAgentEntry, preferredTerminal: RadarTerminalApp) {
        if
            let address = agent.herdrTerminalAddress,
            !address.isEmpty,
            let herdrCommand = RadarProcessRuntime.resolveTool("herdr-app"),
            let payloadData = try? JSONSerialization.data(withJSONObject: ["terminal": address]),
            let payload = String(data: payloadData, encoding: .utf8)
        {
            activateApplication(named: "Herdr")
            Task.detached(priority: .userInitiated) {
                _ = RadarProcessRuntime.run(
                    executable: herdrCommand,
                    arguments: ["do", "pane.focus", payload],
                    timeout: RadarProcessRuntime.timeout
                )
            }
            return
        }

        guard let workingDirectory = agent.workingDirectory, !workingDirectory.isEmpty else {
            return
        }

        let applicationName: String
        switch preferredTerminal {
        case .automatic, .herdr, .terminal:
            applicationName = "Terminal"
        case .iterm:
            applicationName = "iTerm"
        case .ghostty:
            applicationName = "Ghostty"
        case .warp:
            applicationName = "Warp"
        }
        Task.detached(priority: .userInitiated) {
            _ = RadarProcessRuntime.run(
                executable: "/usr/bin/open",
                arguments: ["-a", applicationName, workingDirectory],
                timeout: RadarProcessRuntime.timeout
            )
        }
    }

    @MainActor
    private func activateApplication(named name: String) {
        let lowered = name.lowercased()
        let application = NSWorkspace.shared.runningApplications.first {
            ($0.localizedName ?? "").lowercased().contains(lowered)
        }
        application?.activate(from: NSRunningApplication.current, options: [.activateAllWindows])
    }
}

// MARK: - Subprocess runtime

private struct RadarProcessOutcome: Sendable {
    let exitCode: Int32
    let stdout: String
    let stderr: String
    let timedOut: Bool
    let launchError: String?
}

nonisolated private final class RadarProcessOutputCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()

    func append(_ chunk: Data) {
        lock.lock()
        data.append(chunk)
        lock.unlock()
    }

    func text() -> String {
        lock.lock()
        defer { lock.unlock() }
        return String(decoding: data, as: UTF8.self)
    }
}

nonisolated private enum RadarProcessRuntime {
    static let timeout: TimeInterval = 4

    private static let psPath = "/bin/ps"
    private static let lsofPath = "/usr/sbin/lsof"

    private static let processTableArguments = ["-axo", "pid=,ppid=,pcpu=,rss=,comm="]
    private static let processArgumentsArguments = ["-axo", "pid=,args="]
    private static let lsofArgumentsPrefix = ["-a", "-d", "cwd", "-Fn", "-p"]

    static func scan(
        customPatterns: [String],
        enableHerdr: Bool
    ) -> (agents: [RadarAgentEntry], herdrAvailable: Bool) {
        let selfPID = ProcessInfo.processInfo.processIdentifier
        let herdrCommand = resolveTool("hc")
        let herdrAvailable = herdrCommand != nil

        let tableOutcome = run(
            executable: psPath,
            arguments: processTableArguments,
            timeout: timeout
        )
        guard tableOutcome.launchError == nil, !tableOutcome.timedOut else {
            return ([], herdrAvailable)
        }

        let argsOutcome = run(
            executable: psPath,
            arguments: processArgumentsArguments,
            timeout: timeout
        )
        let processes = RadarProcessParser.parseProcessTable(
            psOutput: tableOutcome.stdout,
            argsOutput: argsOutcome.timedOut ? nil : argsOutcome.stdout
        )

        let candidates = processes.filter { process in
            process.pid > 1
                && process.pid != selfPID
                && RadarProcessParser.classify(process, customPatterns: customPatterns) != nil
        }
        guard !candidates.isEmpty else {
            return ([], herdrAvailable)
        }

        let directories: [Int32: String]
        let directoryOutcome = run(
            executable: lsofPath,
            arguments: lsofArgumentsPrefix + [candidates.map { String($0.pid) }.joined(separator: ",")],
            timeout: timeout
        )
        if directoryOutcome.launchError == nil, !directoryOutcome.timedOut {
            directories = RadarProcessParser.parseWorkingDirectories(lsofOutput: directoryOutcome.stdout)
        } else {
            directories = [:]
        }

        var sessions: [HerdrSessionSnapshot] = []
        if enableHerdr, let herdrCommand {
            let herdrOutcome = run(
                executable: herdrCommand,
                arguments: ["ls", "--json"],
                timeout: timeout
            )
            if herdrOutcome.launchError == nil, !herdrOutcome.timedOut {
                sessions = RadarProcessParser.parseHerdrSessions(json: herdrOutcome.stdout)
            }
        }

        let agents = RadarProcessParser.buildAgents(
            processes: candidates,
            workingDirectories: directories,
            herdrSessions: sessions,
            selfPID: selfPID,
            customPatterns: customPatterns
        )

        var gitContexts: [String: RadarGitContext?] = [:]
        let enriched = agents.map { agent -> RadarAgentEntry in
            guard let directory = agent.workingDirectory, !directory.isEmpty else {
                return agent
            }
            let context: RadarGitContext?
            if let cached = gitContexts[directory] {
                context = cached
            } else {
                context = RadarProcessParser.resolveGitContext(startingAt: directory)
                gitContexts[directory] = context
            }
            guard let context else { return agent }
            return RadarAgentEntry(
                pid: agent.pid,
                name: agent.name,
                kind: agent.kind,
                status: agent.status,
                cpuPercent: agent.cpuPercent,
                memoryBytes: agent.memoryBytes,
                workingDirectory: agent.workingDirectory,
                repoName: (context.root as NSString).lastPathComponent,
                branch: context.branch,
                herdrTerminalAddress: agent.herdrTerminalAddress,
                herdrTabName: agent.herdrTabName,
                isBellArmed: agent.isBellArmed
            )
        }
        return (enriched, herdrAvailable)
    }

    /// Looks up a CLI in the inherited PATH plus the usual Homebrew and
    /// `~/.local/bin` locations without spawning `which`.
    static func resolveTool(_ name: String) -> String? {
        var directories: [String] = []
        if let path = ProcessInfo.processInfo.environment["PATH"] {
            directories.append(contentsOf: path.split(separator: ":").map(String.init))
        }
        directories.append(contentsOf: [
            (NSHomeDirectory() as NSString).appendingPathComponent(".local/bin"),
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "/usr/bin",
            "/bin",
        ])

        for directory in directories {
            let candidate = (directory as NSString).appendingPathComponent(name)
            if FileManager.default.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }

    static func run(
        executable: String,
        arguments: [String],
        timeout: TimeInterval
    ) -> RadarProcessOutcome {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        do {
            try process.run()
        } catch {
            return RadarProcessOutcome(
                exitCode: -1,
                stdout: "",
                stderr: "",
                timedOut: false,
                launchError: error.localizedDescription
            )
        }
        stdoutPipe.fileHandleForWriting.closeFile()
        stderrPipe.fileHandleForWriting.closeFile()

        let stdoutCollector = RadarProcessOutputCollector()
        let stderrCollector = RadarProcessOutputCollector()
        let group = DispatchGroup()
        let queue = DispatchQueue.global(qos: .userInitiated)
        group.enter()
        queue.async {
            stdoutCollector.append(stdoutPipe.fileHandleForReading.readDataToEndOfFile())
            group.leave()
        }
        group.enter()
        queue.async {
            stderrCollector.append(stderrPipe.fileHandleForReading.readDataToEndOfFile())
            group.leave()
        }

        var timedOut = false
        let deadline = Date().addingTimeInterval(timeout)
        while process.isRunning && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.02)
        }
        if process.isRunning {
            timedOut = true
            process.terminate()
            let graceDeadline = Date().addingTimeInterval(0.25)
            while process.isRunning && Date() < graceDeadline {
                Thread.sleep(forTimeInterval: 0.02)
            }
            if process.isRunning {
                _ = kill(process.processIdentifier, SIGKILL)
            }
        }
        process.waitUntilExit()
        _ = group.wait(timeout: .now() + 1)

        return RadarProcessOutcome(
            exitCode: process.terminationStatus,
            stdout: stdoutCollector.text(),
            stderr: stderrCollector.text(),
            timedOut: timedOut,
            launchError: nil
        )
    }
}
