import Darwin
import DobbyCore

/// Performs kernel, socket and system-stat polling off the main actor so the UI stays responsive.
actor ProcessCollector {
    private let sampler = ProcessSampler()
    private let scanner = PortScanner()

    func sampleProcessesAndSockets() -> (processes: [ProcessSnapshot], sockets: [SocketEntry]) {
        let processes = sampler.snapshot()
        let sockets = scanner.scan(pids: processes.map(\.pid))
        return (processes, sockets)
    }

    func sampleProcesses() -> [ProcessSnapshot] {
        sampler.snapshot()
    }

    func scanSockets() -> [SocketEntry] {
        scanner.scan()
    }

    func sampleSystem() -> (ticks: CPUTicks?, interfaces: [UInt16: NetworkCounters]?, memory: MemoryStats?) {
        (SystemStats.cpuTicks(), NetworkStats.interfaces(), SystemStats.memory())
    }

    func resolveNetworkIdentities(rates: [pid_t: NetworkRate], baseline: [pid_t: ProcessIdentity]) -> [ProcessIdentity: NetworkRate] {
        var resolved: [ProcessIdentity: NetworkRate] = [:]
        resolved.reserveCapacity(rates.count)
        for (pid, rate) in rates {
            guard let identity = baseline[pid], (try? ProcessIdentity.current(pid: pid)) == identity else { continue }
            resolved[identity] = rate
        }
        return resolved
    }
}
