import DobbyCore
import SwiftUI

/// The panel. Each section is its own view so SwiftUI's observation tracking re-renders only the
/// sections whose data changed.
struct ContentView: View {
    @Bindable var monitor: ProcessMonitor
    @Bindable var theme: ThemeSettings
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.rendersOffscreenSnapshot) private var rendersOffscreenSnapshot
    @FocusState private var searchFocused: Bool
    private let launchAtLogin = LaunchAtLoginSettings.shared

    var body: some View {
        let highContrast = contrast == .increased
        Group {
            if monitor.isShowingSettings {
                SettingsView(monitor: monitor, theme: theme)
            } else {
                VStack(spacing: 0) {
                    VitalTiles(monitor: monitor)
                        .padding(.horizontal, 10)
                        .padding(.top, 10)
                        .padding(.bottom, 8)
                    DetailSection(monitor: monitor)
                        .padding(.horizontal, 10)
                        .padding(.bottom, 8)
                    SearchToolbar(monitor: monitor, searchFocused: $searchFocused)
                        .padding(.horizontal, 10)
                        .padding(.bottom, 8)
                    if monitor.isExplainingSystemAccess {
                        SystemAccessExplainer(monitor: monitor)
                            .padding(.horizontal, 10)
                            .padding(.bottom, 8)
                    }
                    ListSection(monitor: monitor)
                        .padding(.horizontal, 10)
                        .padding(.bottom, 8)
                    InspectorSection(monitor: monitor)
                    FooterBar(monitor: monitor)
                }
            }
        }
        .frame(width: PanelChrome.width, height: PanelChrome.height)
        .background {
            if reduceTransparency || highContrast || rendersOffscreenSnapshot {
                PanelChrome.shape.fill(Palette.opaqueBackground)
            }
        }
        .clipShape(PanelChrome.shape)
        .overlay(
            PanelChrome.shape
                .strokeBorder(Palette.specular, lineWidth: 0.75)
                .opacity((reduceTransparency || highContrast) ? 0.25 : 0.80)
        )
        .background(WindowVisibilityReader { visible in
            monitor.setVisible(visible)
            if visible {
                searchFocused = true
                launchAtLogin.refresh()
            }
        })
        .modifier(KeyboardControls(monitor: monitor))
        .background(ShortcutButtons(monitor: monitor))
    }
}

private func percent(_ fraction: Double) -> String {
    "\(Int((fraction * 100).rounded()))%"
}

// MARK: - Tiles

private struct VitalTiles: View {
    let monitor: ProcessMonitor
    @Environment(\.rendersOffscreenSnapshot) private var rendersOffscreenSnapshot

    var body: some View {
        if rendersOffscreenSnapshot {
            tiles
        } else {
            GlassEffectContainer(spacing: 6) {
                tiles
            }
        }
    }

    private var tiles: some View {
        HStack(spacing: 6) {
            let load = monitor.cpuLoad
            VitalTile(
                title: "CPU",
                symbol: "cpu",
                accentColor: Palette.user,
                value: load.map { percent($0.total) } ?? "—",
                detail: "\(SystemStats.coreCount) cores",
                segments: [.init(fraction: load?.user ?? 0, color: Palette.user), .init(fraction: load?.system ?? 0, color: Palette.system)],
                isSelected: monitor.tab == .cpu
            ) { monitor.tab = .cpu }

            let memory = monitor.memory
            let pressureStyle = PressureStyle(memory?.pressure)
            VitalTile(
                title: "Memory",
                symbol: "memorychip",
                accentColor: pressureStyle.color,
                value: memory.map { UsageFormat.compactBytes($0.usedBytes) } ?? "—",
                detail: memory.map { "of \(wholeGigabytes($0.totalBytes))" } ?? "—",
                detailColor: memory.map { $0.pressure == .normal ? Color.secondary : pressureStyle.textColor } ?? .secondary,
                segments: [.init(fraction: memory.map { Double($0.usedBytes) / Double(max($0.totalBytes, 1)) } ?? 0, color: pressureStyle.color)],
                isSelected: monitor.tab == .memory
            ) { monitor.tab = .memory }

            let totalPorts = monitor.totalPortCount
            let lanPorts = monitor.totalNetworkPortCount
            let networkFraction = totalPorts == 0 ? 0 : Double(lanPorts) / Double(totalPorts)
            VitalTile(
                title: "Ports",
                symbol: "network",
                accentColor: Palette.ports,
                value: monitor.hasSampled ? String(totalPorts) : "—",
                detail: "\(lanPorts) on LAN",
                detailColor: lanPorts > 0 ? Palette.warning : .secondary,
                segments: totalPorts == 0 ? [] : [.init(fraction: networkFraction, color: Palette.warningFill), .init(fraction: 1 - networkFraction, color: Palette.neutralBar)],
                isSelected: monitor.tab == .ports
            ) { monitor.tab = .ports }

            let traffic = monitor.network
            VitalTile(
                title: "Network",
                symbol: "arrow.up.arrow.down",
                accentColor: Palette.networkUp,
                value: traffic.map { UsageFormat.rate($0.download) } ?? "—",
                detail: traffic.map { "↑ \(UsageFormat.rate($0.upload))" } ?? "—",
                segments: traffic.map { rate in
                    let scale = max(rate.total, 1024)
                    return [.init(fraction: rate.download / scale, color: Palette.user), .init(fraction: rate.upload / scale, color: Palette.networkUp)]
                } ?? [],
                isSelected: monitor.tab == .network
            ) { monitor.tab = .network }
            .help("Download and upload speed across this Mac's physical network interfaces")
        }
    }

    private func wholeGigabytes(_ bytes: UInt64) -> String {
        "\(Int((Double(bytes) / Double(1 << 30)).rounded())) GB"
    }
}

struct PressureStyle {
    let label: String
    let color: Color
    let textColor: Color

    init(_ pressure: MemoryPressure?) {
        switch pressure {
        case .warning: (label, color, textColor) = ("High", Palette.warningFill, Palette.warning)
        case .critical: (label, color, textColor) = ("Critical", Palette.system, Palette.critical)
        case .normal: (label, color, textColor) = ("Normal", Palette.memory, Palette.memory)
        case nil: (label, color, textColor) = ("—", Palette.memory, .secondary)
        }
    }
}

// MARK: - Graph or port filters

private struct DetailSection: View {
    let monitor: ProcessMonitor
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: PanelChrome.cardCornerRadius, style: .continuous)
        Group {
            switch monitor.tab {
            case .cpu: cpu
            case .memory: memory
            case .network: network
            case .ports: PortFilters(monitor: monitor)
            }
        }
        .padding(9)
        .background(shape.fill(Palette.cardFill(reduceTransparency: reduceTransparency, highContrast: contrast == .increased)))
        .overlay(shape.strokeBorder(Palette.hairline, lineWidth: 0.75))
    }

    private var network: some View {
        let traffic = monitor.network
        let scale = max(monitor.networkHistory.map(\.total).max() ?? 0, 1024)
        return GraphWithLegend(
            series: [
                .init(values: monitor.networkHistory.map { $0.download / scale }, color: Palette.user),
                .init(values: monitor.networkHistory.map { $0.upload / scale }, color: Palette.networkUp),
            ],
            scale: UsageFormat.rate(scale),
            span: monitor.historySpan,
            legend: [
                LegendItem(label: "Download", value: traffic.map { UsageFormat.rate($0.download) } ?? "—", swatch: Palette.user),
                LegendItem(label: "Upload", value: traffic.map { UsageFormat.rate($0.upload) } ?? "—", swatch: Palette.networkUp),
            ],
            valueWidth: Column.network
        )
    }

    private var cpu: some View {
        let load = monitor.cpuLoad
        return GraphWithLegend(
            series: [
                .init(values: monitor.cpuHistory.map(\.user), color: Palette.user),
                .init(values: monitor.cpuHistory.map(\.system), color: Palette.system),
            ],
            scale: "100%",
            span: monitor.historySpan,
            legend: [
                LegendItem(label: "User", value: load.map { percent($0.user) } ?? "—", swatch: Palette.user),
                LegendItem(label: "System", value: load.map { percent($0.system) } ?? "—", swatch: Palette.system),
                LegendItem(label: "Idle", value: load.map { percent(1 - $0.total) } ?? "—"),
                LegendItem(label: "Cores", value: String(SystemStats.coreCount)),
            ]
        )
    }

    private var memory: some View {
        let stats = monitor.memory
        let pressure = PressureStyle(stats?.pressure)
        return GraphWithLegend(
            series: [.init(values: monitor.memoryHistory, color: pressure.color)],
            scale: stats.map { UsageFormat.compactBytes($0.totalBytes) } ?? "",
            span: monitor.historySpan,
            legend: [
                LegendItem(label: "App", value: stats.map { UsageFormat.compactBytes($0.appBytes) } ?? "—"),
                LegendItem(label: "Wired", value: stats.map { UsageFormat.compactBytes($0.wiredBytes) } ?? "—"),
                LegendItem(label: "Compressed", value: stats.map { UsageFormat.compactBytes($0.compressedBytes) } ?? "—"),
                LegendItem(label: "Pressure", value: pressure.label, valueColor: pressure.textColor),
            ]
        )
    }
}

private struct LegendItem: Hashable {
    let label: String
    let value: String
    var swatch: Color?
    var valueColor: Color = .primary
}

private struct GraphWithLegend: View {
    let series: [HistoryGraph.Series]
    let scale: String
    let span: String
    let legend: [LegendItem]
    var valueWidth: CGFloat?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HistoryGraph(series: series, capacity: 90)
                .frame(height: 58)
                .overlay(alignment: .topTrailing) { caption(scale).padding(.top, 4).padding(.trailing, 7) }
                .overlay(alignment: .topLeading) { caption(span).padding(.top, 4).padding(.leading, 7) }
            HStack(spacing: 12) {
                ForEach(legend, id: \.label) { item in
                    HStack(spacing: 5) {
                        if let swatch = item.swatch {
                            RoundedRectangle(cornerRadius: 2).fill(swatch).frame(width: 7, height: 7)
                        }
                        Text(item.label).foregroundStyle(.secondary)
                        Text(item.value)
                            .fontWeight(.semibold)
                            .monospacedDigit()
                            .foregroundStyle(item.valueColor)
                            .frame(width: valueWidth, alignment: .trailing)
                    }
                }
                Spacer(minLength: 0)
            }
            .font(.system(size: 11))
            .lineLimit(1)
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text).font(.system(size: 9.5, weight: .medium)).foregroundStyle(.secondary)
    }
}

private struct PortFilters: View {
    let monitor: ProcessMonitor

    var body: some View {
        let counts = monitor.portCounts
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                PortChip(title: "All", count: counts.all, dot: Palette.ports, isSelected: monitor.portReach == .all, isLAN: false) {
                    monitor.portReach = .all
                }
                PortChip(title: "LAN", count: counts.network, dot: Palette.warningFill, isSelected: monitor.portReach == .network, isLAN: true) {
                    monitor.portReach = .network
                }
                PortChip(title: "Local", count: counts.local, dot: Palette.neutralBar, isSelected: monitor.portReach == .local, isLAN: false) {
                    monitor.portReach = .local
                }
                Spacer(minLength: 4)
                Text("TCP \(counts.tcp) · UDP \(counts.udp)")
                    .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .frame(height: 22)
                    .background(Capsule().fill(Palette.surfaceMuted))
            }
            note
        }
    }

    private var note: some View {
        let (text, isNetwork): (String, Bool) = switch monitor.portReach {
        case .network: ("Accepting connections from other devices on your network. Closing one quits its process.", true)
        case .local: ("Only apps on this Mac can reach these ports.", false)
        case .all: ("Closing a port quits the process that holds it. LAN ports are reachable from other devices.", false)
        }
        return Label(text, systemImage: isNetwork ? "exclamationmark.triangle.fill" : "info.circle.fill")
            .font(.system(size: 11))
            .foregroundStyle(isNetwork ? Palette.warning : .secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(isNetwork ? Palette.warningSoft : Palette.surfaceMuted))
    }

    private struct PortChip: View {
        let title: String
        let count: Int
        let dot: Color
        let isSelected: Bool
        let isLAN: Bool
        let action: () -> Void

        @StateObject private var hover = HoverFlag()

        var body: some View {
            let activeLAN = isLAN && isSelected
            Button(action: action) {
                HStack(spacing: 6) {
                    Circle().fill(dot).frame(width: 7, height: 7)
                    Text(title)
                    Text(String(count)).fontWeight(.semibold).monospacedDigit()
                }
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(activeLAN ? Palette.warning : isSelected ? Color.primary : Color.secondary)
                .padding(.horizontal, 10)
                .frame(height: 26)
                .background(
                    Capsule().fill(
                        activeLAN ? Palette.warningSoft : isSelected ? Palette.fill : hover.isHovered ? Palette.hover : .clear
                    )
                )
                .overlay(Capsule().strokeBorder(activeLAN ? Palette.warningFill.opacity(0.35) : isSelected ? Palette.border : Palette.hairline, lineWidth: 0.75))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .onHover { hover.isHovered = $0 }
            .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        }
    }
}

// MARK: - Search and scope

private struct SearchToolbar: View {
    @Bindable var monitor: ProcessMonitor
    var searchFocused: FocusState<Bool>.Binding
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    private enum Scope: Hashable { case mine, all }

    var body: some View {
        let highContrast = contrast == .increased
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(searchFocused.wrappedValue ? Palette.user : Palette.user.opacity(0.75))
                TextField(monitor.tab == .ports ? "Search port, address, process or PID" : "Search name, app, user or PID", text: $monitor.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .focused(searchFocused)
                    .modifier(KeyboardControls(monitor: monitor))
                if !monitor.query.isEmpty {
                    let count = monitor.tab == .ports ? monitor.portRows.count : monitor.rows.count
                    Text("\(count)")
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .frame(height: 16)
                        .background(Capsule().fill(Palette.fill))
                    Button {
                        monitor.query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Clear search (Esc)")
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Palette.cardFill(reduceTransparency: reduceTransparency, highContrast: highContrast)))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(searchFocused.wrappedValue ? Palette.user.opacity(0.65) : Palette.border, lineWidth: searchFocused.wrappedValue ? 1.25 : 0.75)
            )

            PillSegments(
                options: [
                    .init(value: Scope.mine, title: "Mine"),
                    .init(value: Scope.all, title: "All users", symbol: "shield.fill", symbolColor: Palette.ports, isBusy: monitor.systemAccess == .requesting),
                ],
                selection: monitor.systemAccess != .off ? Scope.all : Scope.mine
            ) { scope in
                scope == .all ? monitor.requestAllUsers() : monitor.showMineOnly()
            }
            .fixedSize()
            .help("Mine: your processes. All users: root and other accounts too (asks for an admin password).")
        }
    }
}

private struct SystemAccessExplainer: View {
    let monitor: ProcessMonitor
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: PanelChrome.cardCornerRadius, style: .continuous)
        VStack(alignment: .trailing, spacing: 9) {
            HStack(alignment: .top, spacing: 10) {
                SquircleIconBadge(symbol: "checkmark.shield.fill", color: Palette.ports, size: 28, symbolSize: 14, isActive: true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Show processes of all users?")
                        .font(.system(size: 12.5, weight: .semibold))
                    Text("Lists and ends processes and ports owned by root and other accounts. Dobby starts a small helper with admin rights. It stops when you switch back to Mine or quit Dobby. Nothing is installed.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 6) {
                Button("Not Now") { monitor.dismissSystemAccessExplanation() }
                    .buttonStyle(FlatButtonStyle())
                Button {
                    monitor.confirmAllUsers()
                } label: {
                    Label("Continue…", systemImage: "lock.fill")
                }
                .buttonStyle(FlatButtonStyle(tint: Palette.selection, prominent: true))
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(12)
        .background(shape.fill(Palette.inspectorFill(reduceTransparency: reduceTransparency, highContrast: contrast == .increased)))
        .overlay(shape.strokeBorder(Palette.border, lineWidth: 0.75))
        .elevated(cornerRadius: PanelChrome.cardCornerRadius)
    }
}

// MARK: - List

private struct ListSection: View {
    let monitor: ProcessMonitor
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: PanelChrome.cardCornerRadius, style: .continuous)
        VStack(spacing: 0) {
            header
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 1) {
                        if monitor.tab == .ports {
                            ForEach(monitor.portRows) { binding in
                                PortRow(
                                    binding: binding,
                                    icon: monitor.icon(forAppBundle: binding.appBundlePath),
                                    state: state(pid: binding.pid, isSelected: monitor.portSelection == binding.id, hasIdentity: binding.identity != nil),
                                    monitor: monitor
                                )
                                .equatable()
                                .id(AnyHashable(binding.id))
                            }
                        } else {
                            ForEach(monitor.rows) { row in
                                ProcessRow(
                                    row: row,
                                    metric: monitor.metric,
                                    scale: monitor.barScale,
                                    icon: monitor.icon(forAppBundle: row.appBundlePath),
                                    state: state(pid: row.pid, isSelected: monitor.selection == row.identity),
                                    monitor: monitor
                                )
                                .equatable()
                                .id(AnyHashable(row.identity))
                            }
                        }
                    }
                    .padding(.horizontal, 4)
                    .padding(.vertical, 4)
                }
                .overlay { emptyState }
                .onHover { monitor.isPointerInList = $0 }
                .onChange(of: monitor.selection) { _, selection in
                    scroll(proxy, to: selection.map { AnyHashable($0) })
                }
                .onChange(of: monitor.portSelection) { _, selection in
                    scroll(proxy, to: selection.map { AnyHashable($0) })
                }
            }
        }
        .background(shape.fill(Palette.cardFill(reduceTransparency: reduceTransparency, highContrast: contrast == .increased)))
        .clipShape(shape)
        .overlay(shape.strokeBorder(Palette.hairline, lineWidth: 0.75))
    }

    @ViewBuilder private var header: some View {
        let isAdminOn = monitor.systemAccess == .on
        if monitor.tab == .ports {
            PortColumnHeader(isAdminOn: isAdminOn, isPaused: monitor.isPointerInList)
        } else {
            ProcessColumnHeader(
                title: monitor.query.isEmpty
                    ? "\(monitor.processCount.formatted()) processes"
                    : "\(monitor.rows.count) \(monitor.rows.count == 1 ? "match" : "matches")",
                isAdminOn: isAdminOn,
                isPaused: monitor.isPointerInList,
                metric: monitor.metric,
                sort: monitor.sort,
                onSort: { monitor.toggleSort($0) }
            )
        }
    }

    private func state(pid: pid_t, isSelected: Bool, hasIdentity: Bool = true) -> RowState {
        RowState(isSelected: isSelected, isProtected: monitor.protectedPIDs.contains(pid), hasIdentity: hasIdentity)
    }

    private func scroll(_ proxy: ScrollViewProxy, to id: AnyHashable?) {
        guard let id, !monitor.isPointerInList else { return }
        proxy.scrollTo(id)
    }

    @ViewBuilder private var emptyState: some View {
        let isEmpty = monitor.tab == .ports ? monitor.portRows.isEmpty : monitor.rows.isEmpty
        if !isEmpty {
            EmptyView()
        } else if monitor.tab == .network, let error = monitor.networkError {
            VStack(spacing: 8) {
                Text(error).font(.system(size: 12)).foregroundStyle(.secondary)
                Button("Try Again") { monitor.updateNetworkSampling() }
                    .buttonStyle(FlatButtonStyle())
            }
        } else if !monitor.hasSampled || (monitor.tab == .network && !monitor.hasSampledNetwork) {
            ProgressView().controlSize(.small)
        } else if !monitor.query.isEmpty {
            VStack(spacing: 8) {
                VStack(spacing: 3) {
                    Text("No results for “\(monitor.query)”")
                        .font(.system(size: 13, weight: .semibold))
                    Text(monitor.tab == .ports ? "Try a port, address, process name or PID" : "Try a name, app, user or PID")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                Button("Clear Search") { monitor.query = "" }
                    .buttonStyle(FlatButtonStyle())
            }
            .padding(.horizontal, 20)
            .multilineTextAlignment(.center)
        } else if monitor.tab == .network {
            ContentUnavailableView(
                "No network activity",
                systemImage: "arrow.up.arrow.down",
                description: Text("No matching process has an external TCP or UDP socket")
            )
        } else if monitor.tab == .ports {
            ContentUnavailableView(
                monitor.portReach == .all ? "No ports in use" : "No \(monitor.portReach == .network ? "LAN" : "local-only") ports",
                systemImage: "network.slash",
                description: Text(monitor.systemAccess == .on ? "No process is listening on a matching port" : "None of your processes is listening on a matching port")
            )
        }
    }
}

// MARK: - Details card

private struct InspectorSection: View {
    let monitor: ProcessMonitor

    var body: some View {
        if let model {
            InspectorCard(model: model, monitor: monitor)
        }
    }

    private var model: InspectorModel? {
        if monitor.tab == .ports {
            guard let id = monitor.portSelection, let binding = monitor.portRows.first(where: { $0.id == id }) else { return nil }
            return InspectorModel(
                port: binding,
                icon: monitor.icon(forAppBundle: binding.appBundlePath),
                otherPorts: monitor.ports(heldBy: binding.pid).filter { $0.id != binding.id },
                isProtected: monitor.protectedPIDs.contains(binding.pid),
                isConfirming: binding.identity != nil && monitor.confirmingForceQuit == binding.identity
            )
        }
        guard let identity = monitor.selection, let row = monitor.rows.first(where: { $0.identity == identity }) else { return nil }
        return InspectorModel(
            process: row,
            metric: monitor.metric,
            icon: monitor.icon(forAppBundle: row.appBundlePath),
            ports: monitor.ports(heldBy: row.pid),
            isProtected: monitor.protectedPIDs.contains(row.pid),
            isConfirming: monitor.confirmingForceQuit == identity
        )
    }
}

// MARK: - Footer

private struct FooterBar: View {
    let monitor: ProcessMonitor
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let highContrast = contrast == .increased
        HStack(spacing: 8) {
            if let notice = monitor.notice {
                Label {
                    Text(notice.text).foregroundStyle(notice.isError ? Palette.critical : .primary)
                } icon: {
                    Image(systemName: notice.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(notice.isError ? Palette.critical : Palette.memory)
                }
                .lineLimit(1)
                .truncationMode(.middle)
            } else {
                HStack(spacing: 10) {
                    ForEach(hints, id: \.label) { hint in
                        HStack(spacing: 4) {
                            if let key = hint.key { KeyCap(key: key) }
                            Text(hint.label)
                        }
                    }
                }
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            HStack(spacing: 4) {
                Button {
                    monitor.refreshNow()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Palette.user)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(IconButtonStyle(cornerRadius: 12, backing: Palette.fill))
                .help("Refresh now (⌘R)")
                .accessibilityLabel("Refresh now")

                Button {
                    monitor.isShowingSettings = true
                } label: {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Palette.ports)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(IconButtonStyle(cornerRadius: 12, backing: Palette.fill))
                .help("Settings (⌘,)")
                .accessibilityLabel("Settings")

                Button {
                    NSApp.terminate(nil)
                } label: {
                    Image(systemName: "power")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Palette.critical)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(IconButtonStyle(cornerRadius: 12, backing: Palette.fill))
                .keyboardShortcut("q")
                .help("Quit Dobby (⌘Q)")
                .accessibilityLabel("Quit Dobby")
            }
        }
        .font(.system(size: 11))
        .lineLimit(1)
        .padding(.leading, 12)
        .padding(.trailing, 10)
        .frame(height: 36)
        .background(Palette.footerFill(reduceTransparency: reduceTransparency, highContrast: highContrast))
        .overlay(alignment: .top) { Hairline() }
    }

    private var hints: [(key: String?, label: String)] {
        guard monitor.hasSelection else { return [("↑↓", "Select"), (nil, "Type to search")] }
        var hints: [(key: String?, label: String)] = [("⌘⌫", "Quit")]
        if ProcessIdentity.supportsSignals { hints.append(("⌥⌘⌫", "Force quit")) }
        hints.append(("esc", "Close"))
        return hints
    }
}

// MARK: - Keyboard

/// Arrow keys move the selection; works while the search field has focus.
private struct KeyboardControls: ViewModifier {
    let monitor: ProcessMonitor

    func body(content: Content) -> some View {
        content
            .onKeyPress(.upArrow) {
                guard !monitor.isShowingSettings else { return .ignored }
                monitor.moveSelection(by: -1)
                return .handled
            }
            .onKeyPress(.downArrow) {
                guard !monitor.isShowingSettings else { return .ignored }
                monitor.moveSelection(by: 1)
                return .handled
            }
    }
}

/// ⌘⌫ quits, ⌥⌘⌫ force quits (press twice), ⌘R refreshes, ⌘, opens settings, Esc backs out one step.
/// These are button key equivalents because a focused text field swallows such keys before onKeyPress sees them.
/// Each is disabled when it has nothing to do, so the key falls through (⌘⌫ edits text, Esc closes the panel).
private struct ShortcutButtons: View {
    let monitor: ProcessMonitor

    var body: some View {
        let target = monitor.isShowingSettings ? nil : monitor.selectedTarget
        ZStack {
            Button("Quit Selected Process") {
                if let target { monitor.quit(identity: target.identity, name: target.name) }
            }
            .keyboardShortcut(.delete, modifiers: .command)
            .disabled(target == nil)

            Button("Force Quit Selected Process") {
                if let target { monitor.forceQuit(identity: target.identity, name: target.name) }
            }
            .keyboardShortcut(.delete, modifiers: [.command, .option])
            .disabled(target == nil || !ProcessIdentity.supportsSignals)

            Button("Refresh") {
                monitor.refreshNow()
            }
            .keyboardShortcut("r", modifiers: .command)
            .disabled(monitor.isShowingSettings)

            Button("Settings") {
                monitor.isShowingSettings.toggle()
            }
            .keyboardShortcut(",", modifiers: .command)

            Button("Cancel") {
                monitor.cancel()
            }
            .keyboardShortcut(.cancelAction)
            .disabled(!monitor.canCancel)
        }
        .opacity(0)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }
}
