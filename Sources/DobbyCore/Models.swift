import Darwin

/// Raw per-process counters captured at one point in time.
public struct ProcessSnapshot: Equatable, Sendable, Codable {
    public let pid: pid_t
    public let startTime: UInt64
    public var identity: ProcessIdentity { ProcessIdentity(pid: pid, startTime: startTime) }
    public let name: String
    public let path: String?
    /// Owning user; `uid_t.max` when it couldn't be read.
    public let uid: uid_t
    /// Cumulative user + system CPU time.
    public let cpuTimeNanos: UInt64
    /// Physical footprint, the same figure Activity Monitor shows as "Memory".
    public let memoryBytes: UInt64

    public init(pid: pid_t, startTime: UInt64, name: String, path: String?, uid: uid_t, cpuTimeNanos: UInt64, memoryBytes: UInt64) {
        self.pid = pid
        self.name = name
        self.path = path
        self.uid = uid
        self.startTime = startTime
        self.cpuTimeNanos = cpuTimeNanos
        self.memoryBytes = memoryBytes
    }
}

/// A process with usage derived from two consecutive snapshots.
public struct ProcessUsage: Identifiable, Equatable, Sendable {
    public let pid: pid_t
    public let startTime: UInt64
    public var identity: ProcessIdentity { ProcessIdentity(pid: pid, startTime: startTime) }
    public var name: String
    public let path: String?
    public let uid: uid_t
    /// Account name for `uid`, filled in by the caller (e.g. "root").
    public var ownerName: String?
    /// Percent of one core; multi-threaded processes can exceed 100.
    public let cpuPercent: Double
    public let memoryBytes: UInt64
    /// Nil until socket traffic has been sampled, or when this process has no network sockets.
    public var network: NetworkRate?
    private let pathExecutableName: String?
    /// The outermost `.app` bundle containing the executable, if any.
    public let appBundlePath: String?
    /// Name of the app this process helps, or nil when it is the app's main executable or not part of an app.
    public let owningAppName: String?

    public var id: ProcessIdentity { identity }

    public init(pid: pid_t, startTime: UInt64, name: String, path: String?, uid: uid_t, cpuPercent: Double, memoryBytes: UInt64) {
        self.pid = pid
        self.name = name
        self.path = path
        self.uid = uid
        self.startTime = startTime
        self.cpuPercent = cpuPercent
        self.memoryBytes = memoryBytes
        self.pathExecutableName = path.flatMap { path in
            let trimmed = path.hasSuffix("/") ? path.dropLast() : Substring(path)
            guard !trimmed.isEmpty else { return nil }
            if let slash = trimmed.lastIndex(of: "/") {
                return String(trimmed[trimmed.index(after: slash)...])
            }
            return String(trimmed)
        }
        let bundlePath = path.flatMap(AppBundle.outermostAppPath(in:))
        self.appBundlePath = bundlePath
        if let path, let bundlePath {
            let mainExecutableDir = bundlePath + "/Contents/MacOS/"
            if path.hasPrefix(mainExecutableDir), !path.dropFirst(mainExecutableDir.count).contains("/") {
                self.owningAppName = nil
            } else {
                self.owningAppName = AppBundle.displayName(ofAppPath: bundlePath)
            }
        } else {
            self.owningAppName = nil
        }
    }

    /// Executable file name, independent of any user-facing app name.
    public var executableName: String {
        pathExecutableName ?? name
    }
}

public enum Metric: String, CaseIterable, Sendable {
    case cpu
    case memory
    case network
}

/// Processes whose termination crashes or logs out the session; Dobby refuses to end them.
public enum SystemProcesses {
    private static let critical: Set<String> = ["kernel_task", "launchd", "WindowServer", "loginwindow"]

    public static func isCritical(pid: pid_t, executableName: String) -> Bool {
        pid <= 1 || critical.contains(executableName)
    }
}

/// How a process reads in a list row: helpers sit under their app ("Google Chrome" · "Renderer helper").
public struct ProcessDisplayLabel: Equatable, Sendable {
    public let title: String
    public let detail: String?

    public init(title: String, detail: String?) {
        self.title = title
        self.detail = detail
    }
}

extension ProcessDisplayLabel {
    /// `otherOwner` is the owning account when it isn't the current user.
    public init(name: String, owningAppName: String?, otherOwner: String?) {
        var parts: [String] = []
        var title = name
        if let owningAppName {
            title = owningAppName
            parts.append(Self.helperRole(of: name) ?? name)
        }
        if let otherOwner { parts.append(otherOwner) }
        self.init(title: title, detail: parts.isEmpty ? nil : parts.joined(separator: " · "))
    }

    /// "X Helper (Renderer)" -> "Renderer helper", "X Helper" -> "Helper"; nil for other names.
    private static func helperRole(of name: String) -> String? {
        if name.hasSuffix(")"), let open = name.lastIndex(of: "(") {
            let role = name[name.index(after: open)..<name.index(before: name.endIndex)]
            if !role.isEmpty { return "\(role) helper" }
        }
        return name.hasSuffix("Helper") ? "Helper" : nil
    }
}

extension ProcessUsage {
    public func displayLabel(currentUID: uid_t) -> ProcessDisplayLabel {
        ProcessDisplayLabel(name: name, owningAppName: owningAppName, otherOwner: uid == currentUID ? nil : ownerName)
    }
}
