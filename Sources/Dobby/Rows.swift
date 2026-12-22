import AppKit
import DobbyCore
import SwiftUI

// Column widths shared by rows and their headers.
enum Column {
    static let pid: CGFloat = 48
    static let bar: CGFloat = 36
    static let value: CGFloat = 62
    static let port: CGFloat = 48
    static let proto: CGFloat = 34
    static let reach: CGFloat = 58
    static let network: CGFloat = 68
    static let action: CGFloat = 22
    static let rowHeight: CGFloat = 32
}

/// Read once per process lifetime instead of inside every row body.
private let currentUID = getuid()
private let currentUserName = NSUserName()

struct RowState: Equatable {
    var isSelected: Bool
    /// Critical system process that Dobby won't end.
    var isProtected: Bool
    var hasIdentity = true

    var primary: Color { isSelected ? .white : .primary }
    var secondary: Color { isSelected ? .white.opacity(0.82) : .secondary }
}

/// Rows hold values plus the monitor (a stable reference) instead of closures, so SwiftUI can skip
/// re-rendering rows whose values didn't change. Hover is local `@StateObject` so pointer motion only
/// updates the two affected rows instead of redrawing the entire list.
struct ProcessRow: View, @MainActor Equatable {
    let row: ProcessUsage
    let metric: Metric
    let scale: Double
    let icon: NSImage
    let state: RowState
    let monitor: ProcessMonitor

    @StateObject private var hover = HoverFlag()

    static func == (a: Self, b: Self) -> Bool {
        a.row == b.row && a.metric == b.metric && a.scale == b.scale && a.icon === b.icon && a.state == b.state
    }

    var body: some View {
        let value = ProcessRanking.value(of: row, metric)
        let heat = Heat.forValue(value, metric: metric)
        let label = row.displayLabel(currentUID: currentUID)
        HStack(spacing: 8) {
            AppIcon(image: icon, size: 20)
            NameLabel(title: label.title, detail: label.detail, state: state)
            Spacer(minLength: 4)
            Text(String(row.pid))
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(state.secondary)
                .frame(width: Column.pid, alignment: .trailing)
            if metric == .network {
                networkValue(row.network?.upload ?? 0, label: "Upload")
                networkValue(row.network?.download ?? 0, label: "Download")
            } else {
                MiniBar(
                    fraction: value / max(scale, 1),
                    color: state.isSelected ? .white : heat.barColor,
                    track: state.isSelected ? .white.opacity(0.28) : Palette.track,
                    width: Column.bar
                )
                Text(formatted(value))
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundStyle(state.isSelected ? .white : heat.textColor)
                    .frame(width: Column.value, alignment: .trailing)
            }
            RowTrailingAction(
                isHovered: hover.isHovered,
                state: state,
                quitHelp: "Quit “\(row.name)” (⌘⌫)"
            ) {
                monitor.quit(identity: row.identity, name: row.name)
            }
        }
        .modifier(RowChrome(isSelected: state.isSelected, isHovered: hover.isHovered) {
            monitor.toggleSelection(row.identity)
        })
        .onHover { hover.isHovered = $0 }
        .contextMenu {
            TerminationMenuItems(monitor: monitor, identity: row.identity, name: row.name)
                .disabled(state.isProtected)
            Divider()
            Button("Copy PID") { Pasteboard.copy(String(row.pid)) }
            if let path = row.path {
                Button("Copy Path") { Pasteboard.copy(path) }
                Button("Show in Finder") { Finder.reveal(row.appBundlePath ?? path) }
            }
        }
    }

    private func networkValue(_ value: Double, label: String) -> some View {
        let isZero = value <= 0
        let textColor: Color = if state.isSelected {
            isZero ? .white.opacity(0.55) : .white
        } else {
            isZero ? Color.secondary.opacity(0.6) : .primary
        }
        return Text(UsageFormat.rate(value))
            .font(.system(size: 11.5, weight: isZero ? .regular : .semibold).monospacedDigit())
            .foregroundStyle(textColor)
            .frame(width: Column.network, alignment: .trailing)
            .accessibilityLabel("\(label): \(UsageFormat.rate(value))")
    }

    private func formatted(_ value: Double) -> String {
        switch metric {
        case .cpu: UsageFormat.percent(value)
        case .memory: UsageFormat.bytes(row.memoryBytes)
        case .network: UsageFormat.rate(value)
        }
    }
}

struct PortRow: View, @MainActor Equatable {
    let binding: PortBinding
    let icon: NSImage
    let state: RowState
    let monitor: ProcessMonitor

    @StateObject private var hover = HoverFlag()

    static func == (a: Self, b: Self) -> Bool {
        a.binding == b.binding && a.icon === b.icon && a.state == b.state
    }

    var body: some View {
        let label = binding.displayLabel(currentUser: currentUserName)
        HStack(spacing: 8) {
            Text(String(binding.port))
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundStyle(state.primary)
                .frame(width: Column.port, alignment: .leading)
            ProtocolPill(proto: binding.proto, isSelected: state.isSelected)
                .frame(width: Column.proto, alignment: .leading)
            AppIcon(image: icon, size: 18)
            NameLabel(title: label.title, detail: label.detail, state: state)
            Spacer(minLength: 4)
            Text(String(binding.pid))
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(state.secondary)
                .frame(width: Column.pid, alignment: .trailing)
            ReachPill(isNetwork: binding.isNetworkReachable, isSelected: state.isSelected)
                .frame(width: Column.reach, alignment: .trailing)
            RowTrailingAction(
                isHovered: hover.isHovered,
                state: state,
                quitHelp: "Quit “\(binding.name)”, which holds this port (⌘⌫)"
            ) {
                if let identity = binding.identity { monitor.quit(identity: identity, name: binding.name) }
            }
        }
        .modifier(RowChrome(isSelected: state.isSelected, isHovered: hover.isHovered) {
            monitor.togglePortSelection(binding.id)
        })
        .onHover { hover.isHovered = $0 }
        .contextMenu {
            TerminationMenuItems(monitor: monitor, identity: binding.identity, name: binding.name)
                .disabled(state.isProtected)
            Divider()
            Button("Copy Port") { Pasteboard.copy(String(binding.port)) }
            Button("Copy PID") { Pasteboard.copy(String(binding.pid)) }
            if let path = binding.path {
                Button("Show in Finder") { Finder.reveal(binding.appBundlePath ?? path) }
            }
        }
    }
}

private struct ProtocolPill: View {
    let proto: PortProtocol
    var isSelected = false

    var body: some View {
        let isTCP = proto == .tcp
        let color: Color = isTCP ? Palette.user : Palette.networkUp
        Text(proto.rawValue.uppercased())
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(isSelected ? .white : Palette.tintedLabel(color))
            .padding(.horizontal, 5)
            .frame(height: 16)
            .background(
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .fill(isSelected ? Palette.selectedPill : Palette.tintedFill(color))
            )
    }
}

/// "LAN" in orange for network-reachable ports, "Local" otherwise.
struct ReachPill: View {
    let isNetwork: Bool
    var isSelected = false

    var body: some View {
        HStack(spacing: 3) {
            if isNetwork { Image(systemName: "wifi").font(.system(size: 8, weight: .bold)) }
            Text(isNetwork ? "LAN" : "Local")
        }
        .font(.system(size: 10.5, weight: .semibold))
        .foregroundStyle(isSelected ? .white : isNetwork ? Palette.warning : Palette.sectionLabel)
        .padding(.horizontal, 7)
        .frame(height: 18)
        .background(Capsule().fill(isSelected ? Palette.selectedPill : isNetwork ? Palette.warningSoft : Palette.fill))
    }
}

struct ProcessColumnHeader: View {
    let title: String
    let isAdminOn: Bool
    let isPaused: Bool
    let metric: Metric
    let sort: ProcessSort
    let onSort: (ProcessMonitor.SortColumn) -> Void

    var body: some View {
        HStack(spacing: 8) {
            SortableHeaderLabel(
                title: title,
                arrow: nameArrow,
                alignment: .leading
            ) { onSort(.name) }
            HeaderBadges(isAdminOn: isAdminOn, isPaused: isPaused)
            Spacer(minLength: 4)
            SortableHeaderLabel(
                title: "PID",
                arrow: pidArrow,
                alignment: .trailing
            ) { onSort(.pid) }
            .frame(width: Column.pid, alignment: .trailing)

            if metric == .network {
                Button {
                    onSort(.metric)
                } label: {
                    HStack(spacing: 8) {
                        Text("Upload").frame(width: Column.network, alignment: .trailing)
                        HStack(spacing: 3) {
                            Text("Download")
                            if let metricArrow {
                                Image(systemName: metricArrow).font(.system(size: 8, weight: .bold))
                            }
                        }
                        .foregroundStyle(metricArrow != nil ? Color.primary : Color.secondary)
                        .frame(width: Column.network, alignment: .trailing)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                SortableHeaderLabel(
                    title: metric == .cpu ? "CPU" : "Memory",
                    arrow: metricArrow,
                    alignment: .trailing
                ) { onSort(.metric) }
                .frame(width: Column.bar + 8 + Column.value, alignment: .trailing)
            }

            Color.clear.frame(width: Column.action, height: 1)
        }
        .modifier(ColumnHeaderStyle())
        .help(help)
    }

    private var nameArrow: String? {
        switch sort {
        case .nameAscending: "chevron.up"
        case .nameDescending: "chevron.down"
        default: nil
        }
    }

    private var pidArrow: String? {
        switch sort {
        case .pidAscending: "chevron.up"
        case .pidDescending: "chevron.down"
        default: nil
        }
    }

    private var metricArrow: String? {
        switch sort {
        case .metricDescending: "chevron.down"
        case .metricAscending: "chevron.up"
        default: nil
        }
    }

    private var help: String {
        switch metric {
        case .cpu: "CPU is relative to one core (100% = one full core). Click column headers to sort."
        case .memory: "Memory is the process's actual footprint (same as Activity Monitor). Click column headers to sort."
        case .network: "External TCP and UDP traffic in bytes per second. Click column headers to sort."
        }
    }
}

private struct SortableHeaderLabel: View {
    let title: String
    let arrow: String?
    let alignment: Alignment
    let action: () -> Void

    @StateObject private var hover = HoverFlag()

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Text(title)
                if let arrow {
                    Image(systemName: arrow).font(.system(size: 8, weight: .bold))
                }
            }
            .foregroundStyle(arrow != nil || hover.isHovered ? Color.primary : Color.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover.isHovered = $0 }
    }
}

struct PortColumnHeader: View {
    let isAdminOn: Bool
    let isPaused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Text("Port").frame(width: Column.port, alignment: .leading)
            Text("Proto").frame(width: Column.proto, alignment: .leading)
            Text("Process")
            HeaderBadges(isAdminOn: isAdminOn, isPaused: isPaused)
            Spacer(minLength: 4)
            Text("PID").frame(width: Column.pid, alignment: .trailing)
            Text("Reach").frame(width: Column.reach, alignment: .trailing)
            Color.clear.frame(width: Column.action, height: 1)
        }
        .modifier(ColumnHeaderStyle())
    }
}

private struct HeaderBadges: View {
    let isAdminOn: Bool
    let isPaused: Bool

    var body: some View {
        if isAdminOn {
            Badge(text: "Admin", symbol: "shield.fill", foreground: .accentColor, background: Palette.accentSoft)
                .help("The admin helper is running. Choose Mine to stop it.")
        }
        if isPaused {
            Badge(text: "Paused", symbol: "pause.fill")
                .help("Rows hold still while the pointer is over the list")
        }
    }
}

// MARK: - Shared row pieces

/// Dedicated trailing action slot so row icons never disappear or shift horizontally on hover.
private struct RowTrailingAction: View {
    let isHovered: Bool
    let state: RowState
    let quitHelp: String
    let quit: () -> Void

    var body: some View {
        ZStack {
            if isHovered, !state.isProtected, state.hasIdentity {
                Button(action: quit) {
                    Image(systemName: "xmark")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(state.isSelected ? .white : Palette.critical)
                        .frame(width: 18, height: 18)
                        .background(Circle().fill(state.isSelected ? .white.opacity(0.24) : Palette.criticalSoft))
                }
                .buttonStyle(.plain)
                .help(quitHelp)
                .accessibilityLabel("Quit")
            } else if state.isProtected {
                Image(systemName: "lock.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(state.isSelected ? .white.opacity(0.75) : Color.secondary.opacity(0.65))
                    .accessibilityLabel("Protected")
            }
        }
        .frame(width: Column.action, height: 18)
    }
}

private struct NameLabel: View {
    let title: String
    let detail: String?
    let state: RowState

    var body: some View {
        // The title keeps its room; the detail truncates first.
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(title)
                .font(.system(size: 12.5, weight: state.isSelected ? .medium : .regular))
                .foregroundStyle(state.primary)
                .lineLimit(1)
                .truncationMode(.middle)
                .layoutPriority(1)
            if let detail {
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(state.secondary)
                    .lineLimit(1)
            }
        }
    }
}

private struct RowChrome: ViewModifier {
    let isSelected: Bool
    let isHovered: Bool
    let select: () -> Void

    func body(content: Content) -> some View {
        content
            .padding(.leading, 8)
            .padding(.trailing, 8)
            .frame(height: Column.rowHeight)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? Palette.selection : isHovered ? Palette.hover : .clear)
            )
            .contentShape(Rectangle())
            .onTapGesture(perform: select)
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

private struct ColumnHeaderStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .padding(.horizontal, 12)
            .frame(height: 26)
            .overlay(alignment: .bottom) { Hairline() }
    }
}

struct AppIcon: View {
    let image: NSImage
    var size: CGFloat = 20

    var body: some View {
        Image(nsImage: image)
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
    }
}

private struct TerminationMenuItems: View {
    let monitor: ProcessMonitor
    let identity: ProcessIdentity?
    let name: String

    var body: some View {
        Button("Quit") { if let identity { monitor.quit(identity: identity, name: name) } }
            .disabled(identity == nil)
        Button("Force Quit") { if let identity { monitor.forceQuit(identity: identity, name: name, confirmed: true) } }
            .disabled(identity == nil || !ProcessIdentity.supportsSignals)
            .help(ProcessIdentity.supportsSignals ? "End immediately; unsaved data is lost" : "Safe process signals require macOS 15 or later")
    }
}

enum Pasteboard {
    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

enum Finder {
    static func reveal(_ path: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }
}
