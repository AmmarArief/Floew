import Foundation

/// Pure parser for `/usr/sbin/lsof -iTCP -sTCP:LISTEN -P -n -F pcnTu` output.
///
/// `lsof -F` emits one field per line, prefixed by the field letter:
/// `p` PID, `c` command, `n` network address, `T` TCP state, `u` UID.
/// A process header (`p`/`c`/`u`) is followed by one `n`/`T` pair per socket.
public enum PortParser {
    /// Parses raw `lsof -F` output into deterministic, deduplicated listeners.
    ///
    /// - Parameters:
    ///   - lsofOutput: Raw stdout from lsof.
    ///   - protectedProcessNames: Process names that must never be killed.
    ///   - selfPID: Floew's own PID, always treated as protected.
    /// - Returns: Listeners sorted by `(port, pid)` with duplicate `(pid, port)`
    ///   bindings collapsed to the most specific address.
    public static func parse(
        lsofOutput: String,
        protectedProcessNames: [String] = PortsConfig.defaultProtectedProcesses,
        selfPID: Int32 = ProcessInfo.processInfo.processIdentifier
    ) -> [ListeningPort] {
        var byKey: [ListenerKey: ListeningPort] = [:]
        var currentPID: Int32?
        var currentName: String?
        var currentUID: Int?
        var pendingAddress: String?

        func flushPending() {
            guard
                let pid = currentPID,
                let address = pendingAddress,
                let binding = parseAddress(address)
            else {
                pendingAddress = nil
                return
            }
            pendingAddress = nil
            let name = currentName ?? "pid \(pid)"
            let candidate = ListeningPort(
                pid: pid,
                port: binding.port,
                processName: name,
                address: binding.address,
                uid: currentUID,
                isSystemOrProtected: isProtected(
                    processName: name,
                    pid: pid,
                    protectedProcessNames: protectedProcessNames,
                    selfPID: selfPID
                )
            )
            let key = ListenerKey(pid: pid, port: binding.port)
            if let existing = byKey[key] {
                if addressSpecificity(candidate.address) > addressSpecificity(existing.address) {
                    byKey[key] = candidate
                }
            } else {
                byKey[key] = candidate
            }
        }

        for rawLine in lsofOutput.split(whereSeparator: \.isNewline) {
            let line = String(rawLine)
            guard let field = line.first else { continue }
            let value = String(line.dropFirst())

            switch field {
            case "p":
                flushPending()
                currentPID = Int32(value)
                currentName = nil
                currentUID = nil
            case "c":
                currentName = value
            case "u":
                currentUID = Int(value)
            case "n":
                flushPending()
                pendingAddress = value
            case "T":
                // `lsof -F T` emits multiple TCP sub-fields (`TST=LISTEN`, `TQR=0`, `TQS=0`).
                // Only `ST=` carries socket state; queue/option lines must not drop pending listeners.
                guard value.hasPrefix("ST=") else { continue }
                let state = String(value.dropFirst(3))
                if state.uppercased() == "LISTEN" {
                    flushPending()
                } else {
                    pendingAddress = nil
                }
            default:
                // Ignore fields the parser does not request (`g`, `R`, etc.).
                continue
            }
        }
        flushPending()

        return byKey.values.sorted {
            $0.port == $1.port ? $0.pid < $1.pid : $0.port < $1.port
        }
    }

    /// Returns `true` when a process is Floew, a configured protected process,
    /// or a macOS init/system process.
    public static func isProtected(
        processName: String,
        pid: Int32,
        protectedProcessNames: [String],
        selfPID: Int32
    ) -> Bool {
        if pid <= 1 || pid == selfPID { return true }
        let name = processName.lowercased()
        return protectedProcessNames.contains { $0.lowercased() == name }
    }

    /// Filters listeners by a search query matching port, process name, or PID.
    public static func filter(
        _ ports: [ListeningPort],
        searchText: String,
        hideSystemProcesses: Bool
    ) -> [ListeningPort] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return ports.filter { port in
            if hideSystemProcesses && port.isSystemOrProtected { return false }
            guard !query.isEmpty else { return true }
            return String(port.port).contains(query)
                || String(port.pid).contains(query)
                || port.processName.lowercased().contains(query)
        }
    }

    /// Groups listeners by PID for the Tree View, keeping each group's ports
    /// sorted and ordering groups by their lowest port.
    public static func groups(_ ports: [ListeningPort]) -> [PortProcessGroup] {
        let grouped = Dictionary(grouping: ports, by: \.pid)
        return grouped.compactMap { pid, groupPorts in
            let sorted = groupPorts.sorted { $0.port < $1.port }
            guard let first = sorted.first else { return nil }
            return PortProcessGroup(
                pid: pid,
                processName: first.processName,
                isSystemOrProtected: sorted.contains(where: \.isSystemOrProtected),
                ports: sorted
            )
        }
        .sorted {
            let lhs = $0.ports.first?.port ?? 0
            let rhs = $1.ports.first?.port ?? 0
            return lhs == rhs ? $0.pid < $1.pid : lhs < rhs
        }
    }

    // MARK: - Internals

    private struct ListenerKey: Hashable {
        let pid: Int32
        let port: Int
    }

    private struct Binding {
        let address: String
        let port: Int
    }

    /// Splits `127.0.0.1:8787`, `[::1]:3000`, or `*:5000` into address and port.
    private static func parseAddress(_ raw: String) -> Binding? {
        let text = raw.trimmingCharacters(in: .whitespaces)
        guard let colon = text.lastIndex(of: ":") else { return nil }
        let portText = text[text.index(after: colon)...]
        guard
            let port = Int(portText),
            (1...65535).contains(port)
        else { return nil }

        var address = String(text[..<colon])
        if address.hasPrefix("["), address.hasSuffix("]") {
            address = String(address.dropFirst().dropLast())
        }
        if address.isEmpty { address = "*" }
        return Binding(address: address, port: port)
    }

    /// Prefers a concrete bind address over a wildcard when the same process
    /// listens on both IPv4 and IPv6 for one port.
    private static func addressSpecificity(_ address: String) -> Int {
        switch address {
        case "", "*", "::", "0.0.0.0":
            return 0
        case "localhost", "127.0.0.1", "::1":
            return 1
        default:
            return 2
        }
    }
}
