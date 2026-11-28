import Darwin

public enum PortProtocol: String, Sendable, Codable {
    case tcp, udp
}

/// One listening TCP socket or bound, unconnected UDP socket. `address` is "*" for the wildcard.
public struct SocketEntry: Equatable, Sendable, Codable {
    public let pid: pid_t
    public let proto: PortProtocol
    public let address: String
    public let port: UInt16

    public init(pid: pid_t, proto: PortProtocol, address: String, port: UInt16) {
        self.pid = pid
        self.proto = proto
        self.address = address
        self.port = port
    }
}

/// Who can reach a port.
public enum PortExposure: Sendable {
    /// Only this Mac (127.0.0.0/8, ::1, or IPv4-mapped loopback).
    case loopback
    /// Every network interface (0.0.0.0 / ::), i.e. reachable from the network.
    case allInterfaces
    /// Specific non-loopback addresses.
    case specific
}

/// A port held by a process, merged across IPv4/IPv6 sockets.
public struct PortBinding: Identifiable, Equatable, Sendable {
    public let pid: pid_t
    public let identity: ProcessIdentity?
    public let name: String
    public let path: String?
    public let ownerName: String?
    public let proto: PortProtocol
    public let port: UInt16
    public let addresses: [String]
    public let exposure: PortExposure
    public let appBundlePath: String?
    public let owningAppName: String?

    public var id: String { "\(pid)/\(identity?.startTime ?? 0)/\(proto.rawValue)/\(port)" }

    public init(
        pid: pid_t,
        identity: ProcessIdentity?,
        name: String,
        path: String?,
        ownerName: String?,
        proto: PortProtocol,
        port: UInt16,
        addresses: [String]
    ) {
        self.pid = pid
        self.identity = identity
        self.name = name
        self.path = path
        self.ownerName = ownerName
        self.proto = proto
        self.port = port
        self.addresses = addresses
        if addresses.contains("*") {
            self.exposure = .allInterfaces
        } else if addresses.allSatisfy(Self.isLoopback) {
            self.exposure = .loopback
        } else {
            self.exposure = .specific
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

    private static func isLoopback(_ address: String) -> Bool {
        var ipv4 = in_addr()
        if inet_pton(AF_INET, address, &ipv4) == 1 {
            return UInt32(bigEndian: ipv4.s_addr) >> 24 == 127
        }
        var ipv6 = in6_addr()
        guard inet_pton(AF_INET6, address, &ipv6) == 1 else { return false }
        return withUnsafeBytes(of: ipv6) { bytes in
            let loopback = bytes.prefix(15).allSatisfy { $0 == 0 } && bytes[15] == 1
            let mapped = bytes.prefix(10).allSatisfy { $0 == 0 } && bytes[10] == 255 && bytes[11] == 255
            return loopback || (mapped && bytes[12] == 127)
        }
    }

    public func displayLabel(currentUser: String) -> ProcessDisplayLabel {
        ProcessDisplayLabel(
            name: name,
            owningAppName: owningAppName,
            otherOwner: ownerName == currentUser ? nil : ownerName
        )
    }
}

public enum PortList {
    /// Merges sockets that share process, protocol and port; sorts by port, then TCP first, then PID.
    public static func bindings(from entries: [SocketEntry], processes: [pid_t: ProcessUsage]) -> [PortBinding] {
        struct Key: Hashable { let pid: pid_t; let proto: PortProtocol; let port: UInt16 }
        var addresses: [Key: Set<String>] = [:]
        for entry in entries {
            addresses[Key(pid: entry.pid, proto: entry.proto, port: entry.port), default: []].insert(entry.address)
        }
        return addresses.map { key, addresses in
            let process = processes[key.pid]
            return PortBinding(
                pid: key.pid,
                identity: process?.identity,
                name: process?.name ?? "PID \(key.pid)",
                path: process?.path,
                ownerName: process?.ownerName,
                proto: key.proto,
                port: key.port,
                addresses: addresses.sorted()
            )
        }
        .sorted { a, b in
            if a.port != b.port { return a.port < b.port }
            if a.proto != b.proto { return a.proto == .tcp }
            return a.pid < b.pid
        }
    }

    /// Matches port number prefix (":3000" or "3000"), protocol, process/app/user name, address or PID prefix.
    public static func filtered(_ bindings: [PortBinding], query: String) -> [PortBinding] {
        var needle = query.trimmingCharacters(in: .whitespaces)
        guard !needle.isEmpty else { return bindings }
        if needle.hasPrefix(":") { needle.removeFirst() }
        guard !needle.isEmpty else { return bindings }
        return bindings.filter { binding in
            String(binding.port).hasPrefix(needle)
                || binding.proto.rawValue.caseInsensitiveCompare(needle) == .orderedSame
                || binding.name.localizedCaseInsensitiveContains(needle)
                || (binding.owningAppName?.localizedCaseInsensitiveContains(needle) ?? false)
                || (binding.ownerName?.localizedCaseInsensitiveContains(needle) ?? false)
                || binding.addresses.contains { $0.localizedCaseInsensitiveContains(needle) }
                || String(binding.pid).hasPrefix(needle)
        }
    }
}

/// Finds listening sockets by walking each process's file descriptors via libproc.
/// Like the process sampler, only the current user's processes are visible without root.
public struct PortScanner {
    public init() {}

    public func scan() -> [SocketEntry] {
        scan(pids: allPIDs())
    }

    public func scan(pids: [pid_t]) -> [SocketEntry] {
        var fdBuffer: [proc_fdinfo] = []
        var result: [SocketEntry] = []
        for pid in pids {
            appendSockets(of: pid, buffer: &fdBuffer, into: &result)
        }
        return result
    }

    private func appendSockets(of pid: pid_t, buffer fds: inout [proc_fdinfo], into result: inout [SocketEntry]) {
        let needed = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard needed > 0 else { return }
        let stride = MemoryLayout<proc_fdinfo>.stride
        let desiredCount = Int(needed) / stride + 16
        if fds.count < desiredCount {
            fds = [proc_fdinfo](repeating: proc_fdinfo(), count: desiredCount)
        }
        let byteCapacity = Int32(fds.count * stride)
        let used = fds.withUnsafeMutableBytes { proc_pidinfo(pid, PROC_PIDLISTFDS, 0, $0.baseAddress, byteCapacity) }
        guard used > 0 else { return }

        let fdCount = Int(used) / stride
        for index in 0..<fdCount {
            let fdInfo = fds[index]
            if fdInfo.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET),
               let socketEntry = entry(pid: pid, fd: fdInfo.proc_fd) {
                result.append(socketEntry)
            }
        }
    }

    private func entry(pid: pid_t, fd: Int32) -> SocketEntry? {
        var info = socket_fdinfo()
        let size = Int32(MemoryLayout<socket_fdinfo>.size)
        guard proc_pidfdinfo(pid, fd, PROC_PIDFDSOCKETINFO, &info, size) == size else { return nil }
        let socket = info.psi

        let proto: PortProtocol
        let inet: in_sockinfo
        switch socket.soi_kind {
        case Int32(SOCKINFO_TCP):
            guard socket.soi_proto.pri_tcp.tcpsi_state == TSI_S_LISTEN else { return nil }
            proto = .tcp
            inet = socket.soi_proto.pri_tcp.tcpsi_ini
        case Int32(SOCKINFO_IN) where socket.soi_protocol == IPPROTO_UDP:
            inet = socket.soi_proto.pri_in
            // Connected UDP sockets are clients, not services holding a port.
            guard inet.insi_fport == 0 else { return nil }
            proto = .udp
        default:
            return nil
        }

        let port = UInt16(bigEndian: UInt16(truncatingIfNeeded: inet.insi_lport))
        guard port != 0 else { return nil }
        return SocketEntry(pid: pid, proto: proto, address: Self.localAddress(inet), port: port)
    }

    private static func localAddress(_ inet: in_sockinfo) -> String {
        var buffer = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
        if inet.insi_vflag & UInt8(INI_IPV4) != 0 {
            var addr = inet.insi_laddr.ina_46.i46a_addr4
            if addr.s_addr == 0 { return "*" }
            inet_ntop(AF_INET, &addr, &buffer, socklen_t(buffer.count))
        } else {
            var addr = inet.insi_laddr.ina_6
            if withUnsafeBytes(of: addr, { $0.allSatisfy { $0 == 0 } }) { return "*" }
            inet_ntop(AF_INET6, &addr, &buffer, socklen_t(buffer.count))
        }
        return buffer.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
    }
}

/// The Ports tab's reach filter.
public enum PortReach: Sendable, CaseIterable {
    case all, network, local
}

extension PortBinding {
    /// Other devices may connect: listening on every interface or on a specific non-loopback address.
    public var isNetworkReachable: Bool { exposure != .loopback }
}

extension PortList {
    public static func filtered(_ bindings: [PortBinding], reach: PortReach) -> [PortBinding] {
        switch reach {
        case .all: bindings
        case .network: bindings.filter(\.isNetworkReachable)
        case .local: bindings.filter { !$0.isNetworkReachable }
        }
    }
}

/// Network-reachable ports that opened since the user last looked. The first scan is the baseline.
/// Ports are keyed by protocol and number, so a server restarting under a new PID isn't new.
public struct NewNetworkPorts: Sendable {
    public private(set) var unseen: [PortBinding] = []
    private var known: Set<String>?

    public init() {}

    public mutating func update(with bindings: [PortBinding]) {
        let network = bindings.filter(\.isNetworkReachable)
        let keys = Set(network.map(Self.key))
        if let known {
            let unseenKeys = Set(unseen.map(Self.key))
            unseen = network.filter { unseenKeys.contains(Self.key($0)) || !known.contains(Self.key($0)) }
        }
        known = keys
    }

    public mutating func acknowledge() {
        unseen = []
    }

    private static func key(_ binding: PortBinding) -> String {
        "\(binding.proto.rawValue)/\(binding.port)"
    }
}
