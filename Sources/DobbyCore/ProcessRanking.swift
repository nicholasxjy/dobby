import Foundation

public enum ProcessSort: Equatable, Sendable {
    case metricDescending
    case metricAscending
    case nameAscending
    case nameDescending
    case pidAscending
    case pidDescending
}

public enum ProcessRanking {
    /// Filters by name, PID prefix, owning app or owner, then sorts by the chosen `sort` mode.
    public static func ranked(
        _ items: [ProcessUsage],
        by metric: Metric,
        query: String,
        sort: ProcessSort = .metricDescending
    ) -> [ProcessUsage] {
        let needle = query.trimmingCharacters(in: .whitespaces)
        let filtered = needle.isEmpty ? items : items.filter { matches($0, needle) }
        return filtered.sorted { a, b in
            switch sort {
            case .metricDescending:
                let (va, vb) = (value(of: a, metric), value(of: b, metric))
                if va != vb { return va > vb }
                return compareNameThenPID(a, b, ascending: true)
            case .metricAscending:
                let (va, vb) = (value(of: a, metric), value(of: b, metric))
                if va != vb { return va < vb }
                return compareNameThenPID(a, b, ascending: true)
            case .nameAscending:
                return compareNameThenPID(a, b, ascending: true)
            case .nameDescending:
                return compareNameThenPID(a, b, ascending: false)
            case .pidAscending:
                return a.pid < b.pid
            case .pidDescending:
                return a.pid > b.pid
            }
        }
    }

    private static func compareNameThenPID(_ a: ProcessUsage, _ b: ProcessUsage, ascending: Bool) -> Bool {
        let order = compareNames(a.name, b.name)
        if order != .orderedSame {
            return ascending ? (order == .orderedAscending) : (order == .orderedDescending)
        }
        return ascending ? (a.pid < b.pid) : (a.pid > b.pid)
    }

    /// Fast ASCII letter prefix check avoids ICU collation for ~95% of tie-breaking comparisons.
    private static func compareNames(_ a: String, _ b: String) -> ComparisonResult {
        if let firstA = a.utf8.first, let firstB = b.utf8.first {
            let lowerA = asciiLowercasedLetter(firstA)
            let lowerB = asciiLowercasedLetter(firstB)
            if let lowerA, let lowerB, lowerA != lowerB {
                return lowerA < lowerB ? .orderedAscending : .orderedDescending
            }
        }
        return a.localizedStandardCompare(b)
    }

    private static func asciiLowercasedLetter(_ byte: UInt8) -> UInt8? {
        if byte >= 65 && byte <= 90 { return byte + 32 }
        if byte >= 97 && byte <= 122 { return byte }
        return nil
    }

    /// Keeps rows in their previous on-screen order so they don't jump under the pointer.
    /// Rows that disappeared are dropped; new rows are appended in the given order.
    public static func applyingFrozenOrder(_ items: [ProcessUsage], previousOrder: [ProcessIdentity]) -> [ProcessUsage] {
        let position = Dictionary(previousOrder.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        let known = items.filter { position[$0.identity] != nil }.sorted { position[$0.identity]! < position[$1.identity]! }
        let fresh = items.filter { position[$0.identity] == nil }
        return known + fresh
    }

    /// Full-width value for usage bars. The floor keeps an idle list from showing full bars.
    public static func barScale(for items: [ProcessUsage], metric: Metric) -> Double {
        var top = 0.0
        for item in items {
            let v = value(of: item, metric)
            if v > top { top = v }
        }
        switch metric {
        case .cpu: return max(top, 50)
        case .memory: return max(top, Double(1 << 30))
        case .network: return max(top, 1024)
        }
    }

    public static func value(of item: ProcessUsage, _ metric: Metric) -> Double {
        switch metric {
        case .cpu: return item.cpuPercent
        case .memory: return Double(item.memoryBytes)
        case .network: return item.network?.total ?? 0
        }
    }

    private static func matches(_ item: ProcessUsage, _ needle: String) -> Bool {
        item.name.localizedCaseInsensitiveContains(needle)
            || String(item.pid).hasPrefix(needle)
            || (item.owningAppName?.localizedCaseInsensitiveContains(needle) ?? false)
            || (item.ownerName?.localizedCaseInsensitiveContains(needle) ?? false)
    }
}
