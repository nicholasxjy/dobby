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
        let opaque = reduceTransparency || contrast == .increased
        Group {
            if monitor.isShowingSettings {
                SettingsView(monitor: monitor, theme: theme)
            } else {
                VStack(spacing: 0) {
                    VitalTiles(monitor: monitor)
                        .padding(.top, PanelChrome.inset)
                        .padding(.bottom, 7)
                    VStack(spacing: 0) {
                        if !monitor.isExplainingSystemAccess {
                            DetailSection(monitor: monitor)
                            Hairline()
                        }
                        SearchToolbar(monitor: monitor, searchFocused: $searchFocused)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                        if monitor.isExplainingSystemAccess {
                            SystemAccessExplainer(monitor: monitor)
                        }
                        ListSection(monitor: monitor)
                        InspectorSection(monitor: monitor)
                    }
                    .background(Palette.cardFill(reduceTransparency: opaque))
                    .clipShape(PanelChrome.card)
                    .overlay(PanelChrome.card.strokeBorder(opaque ? Palette.border : Palette.hairline, lineWidth: 0.75))
                    FooterBar(monitor: monitor)
                }
                .padding(.horizontal, PanelChrome.inset)
            }
        }
        .frame(width: PanelChrome.width, height: PanelChrome.height)
        .background(Palette.chromeFill(opaque: opaque || rendersOffscreenSnapshot))
        .clipShape(PanelChrome.shape)
        .onChange(of: monitor.isShowingSettings) { _, showing in
            searchFocused = !showing
        }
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
            GlassEffectContainer(spacing: 4) {
                tiles
            }
        }
    }

    private var tiles: some View {
        HStack(spacing: 4) {
            let load = monitor.cpuLoad
            VitalTile(
                title: "CPU",
                symbol: "cpu",
                accentColor: Palette.user,
                value: load.map { percent($0.total) } ?? "—",
                detail: "\(SystemStats.coreCount) cores",
                segments: [.init(fraction: load?.user ?? 0, color: Palette.user), .init(fraction: load?.system ?? 0, color: Palette.kernel)],
                isSelected: monitor.tab == .cpu
            ) { monitor.tab = .cpu }

            let memory = monitor.memory
            let pressureStyle = PressureStyle(memory?.pressure)
            VitalTile(
                title: "Memory",
                symbol: "memorychip",
                accentColor: pressureStyle.color,
                value: memory.map { UsageFormat.compactBytes($0.usedBytes) } ?? "—",
                detail: memory.map { ($0.pressure == .normal ? "of " : "\(pressureStyle.label) · ") + wholeGigabytes($0.totalBytes) } ?? "—",
                detailColor: memory.map { $0.pressure == .normal ? Palette.sectionLabel : pressureStyle.textColor } ?? Palette.sectionLabel,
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
                detail: monitor.hasSampled ? "\(lanPorts) on LAN" : "—",
                detailColor: lanPorts > 0 ? Palette.warning : Palette.sectionLabel,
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

    var body: some View {
        Group {
            switch monitor.tab {
            case .cpu: cpu
            case .memory: memory
            case .network: network
            case .ports: PortFilters(monitor: monitor)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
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
            ]
        )
    }

    private var cpu: some View {
        let load = monitor.cpuLoad
        return GraphWithLegend(
            series: [
                .init(values: monitor.cpuHistory.map(\.user), color: Palette.user),
                .init(values: monitor.cpuHistory.map(\.system), color: Palette.kernel),
            ],
            scale: "100%",
            span: monitor.historySpan,
            legend: [
                LegendItem(label: "User", value: load.map { percent($0.user) } ?? "—", swatch: Palette.user),
                LegendItem(label: "System", value: load.map { percent($0.system) } ?? "—", swatch: Palette.kernel),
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
                LegendItem(label: "Comp.", value: stats.map { UsageFormat.compactBytes($0.compressedBytes) } ?? "—", fullLabel: "Compressed"),
                LegendItem(label: "Pressure", value: pressure.label, valueColor: pressure.textColor),
            ]
        )
    }
}

private struct LegendItem: Hashable {
    let label: String
    let value: String
    var fullLabel: String?
    var swatch: Color?
    var valueColor: Color = .primary
}

private struct GraphWithLegend: View {
    let series: [HistoryGraph.Series]
    let scale: String
    let span: String
    let legend: [LegendItem]

    var body: some View {
        VStack(spacing: 5) {
            HStack(spacing: 4) {
                HistoryGraph(series: series, capacity: 90)
                    .overlay {
                        if series.first?.values.isEmpty != false {
                            Text("Collecting samples…")
                                .font(PanelType.caption)
                                .foregroundStyle(Palette.sectionLabel)
                                .padding(.horizontal, 8)
                                .background(Palette.dataPlateOpaque, in: Capsule())
                        }
                    }
                VStack(alignment: .trailing, spacing: 0) {
                    Text(scale)
                    Spacer()
                    Text(span).help("History window")
                }
                .font(.system(size: 10, weight: .medium).monospacedDigit())
                .foregroundStyle(Palette.sectionLabel)
                .frame(width: legend.count == 2 ? 60 : 48, alignment: .trailing)
                .minimumScaleFactor(0.85)
                .lineLimit(1)
            }
            .frame(height: 46)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("History over \(span), scale up to \(scale)")
            HStack(spacing: 6) {
                ForEach(legend, id: \.label) { item in
                    HStack(spacing: 4) {
                        if let swatch = item.swatch {
                            Circle().fill(swatch).frame(width: 7, height: 7)
                        }
                        Text(item.label).foregroundStyle(Palette.sectionLabel)
                        Text(item.value)
                            .fontWeight(.semibold)
                            .monospacedDigit()
                            .foregroundStyle(item.valueColor)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(item.fullLabel ?? item.label), \(item.value)")
                    .help("\(item.fullLabel ?? item.label)  \(item.value)")
                }
            }
            .font(PanelType.caption)
            .minimumScaleFactor(0.85)
            .lineLimit(1)
            .frame(height: 15)
        }
    }
}

private struct PortFilters: View {
    let monitor: ProcessMonitor

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    filters
                    Spacer(minLength: 4)
                    totals
                }
                VStack(alignment: .leading, spacing: 4) {
                    filters
                    totals
                }
            }
            note
        }
    }

    private var filters: some View {
        let counts = monitor.portCounts
        return HStack(spacing: 6) {
            PortChip(title: "All", count: counts.all, dot: Palette.ports, isSelected: monitor.portReach == .all, isLAN: false) {
                monitor.portReach = .all
            }
            PortChip(title: "LAN", count: counts.network, dot: Palette.warningFill, isSelected: monitor.portReach == .network, isLAN: true) {
                monitor.portReach = .network
            }
            PortChip(title: "Local", count: counts.local, dot: Palette.neutralBar, isSelected: monitor.portReach == .local, isLAN: false) {
                monitor.portReach = .local
            }
        }
        .fixedSize()
    }

    private var totals: some View {
        let counts = monitor.portCounts
        return Text("TCP \(counts.tcp) · UDP \(counts.udp)")
            .font(PanelType.caption.monospacedDigit())
            .foregroundStyle(Palette.sectionLabel)
            .fixedSize()
    }

    private var note: some View {
        let (text, isNetwork): (String, Bool) = switch monitor.portReach {
        case .network: ("Accepting connections from other devices on your network. Closing one quits its process.", true)
        case .local: ("Only apps on this Mac can reach these ports.", false)
        case .all: ("Closing a port quits the process that holds it. LAN ports are reachable from other devices.", false)
        }
        return Label(text, systemImage: isNetwork ? "exclamationmark.triangle.fill" : "info.circle.fill")
            .font(.system(size: 11))
            .foregroundStyle(isNetwork ? Palette.warning : Palette.sectionLabel)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 5)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 38, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(isNetwork ? Palette.warningSoft : .clear))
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
                .foregroundStyle(activeLAN ? Palette.warning : isSelected ? Color.primary : Palette.sectionLabel)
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
    private enum Scope: Hashable { case mine, all }

    var body: some View {
        let prompt = monitor.tab == .ports ? "Search ports, addresses or PIDs" : "Search processes, users or PIDs"
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(searchFocused.wrappedValue ? Palette.user : Palette.sectionLabel)
                TextField(prompt, text: $monitor.query, prompt: Text(prompt).foregroundColor(Palette.sectionLabel))
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .focused(searchFocused)
                    .task {
                        await Task.yield()
                        searchFocused.wrappedValue = true
                    }
                    .modifier(KeyboardControls(monitor: monitor))
                if !monitor.query.isEmpty {
                    let count = monitor.tab == .ports ? monitor.portRows.count : monitor.rows.count
                    Text("\(count)")
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Palette.sectionLabel)
                        .padding(.horizontal, 5)
                        .frame(height: 16)
                        .background(Capsule().fill(Palette.fill))
                    Button {
                        monitor.query = ""
                        searchFocused.wrappedValue = true
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .frame(width: 20, height: 24)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Palette.sectionLabel)
                    .accessibilityLabel("Clear search")
                    .help("Clear search")
                }
            }
            .padding(.horizontal, 10)
            .frame(height: PanelChrome.controlHeight)
            .background(Palette.fill, in: Capsule())
            .overlay(Capsule().strokeBorder(searchFocused.wrappedValue ? Palette.user : Color.clear, lineWidth: 1.25))

            PillSegments(
                options: [
                    .init(value: Scope.mine, title: "Mine"),
                    .init(value: Scope.all, title: "All users", symbol: "shield.fill", symbolColor: Palette.ports, isBusy: monitor.systemAccess == .requesting),
                ],
                selection: monitor.systemAccess != .off ? Scope.all : Scope.mine,
                usesPlate: false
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

    var body: some View {
        VStack(alignment: .trailing, spacing: 9) {
            HStack(alignment: .top, spacing: 10) {
                SquircleIconBadge(symbol: "checkmark.shield.fill", color: Palette.ports, size: 28, symbolSize: 14, isActive: true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Show processes of all users?")
                        .font(.system(size: 12.5, weight: .semibold))
                    Text("All users lets you inspect and quit processes owned by other accounts, including root. A temporary helper runs with admin rights until you choose Mine or quit Dobby. Nothing is installed.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Palette.sectionLabel)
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
        .background(Palette.fill)
        .accessibilityElement(children: .contain)
    }
}

// MARK: - List

private struct ListSection: View {
    let monitor: ProcessMonitor

    var body: some View {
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
                            }
                        }
                    }
                    .padding(.horizontal, 4)
                    .padding(.vertical, 4)
                }
                .overlay { emptyState }
                .onHover { monitor.isPointerInList = $0 }
                .onChange(of: monitor.selection) { _, selection in
                    scroll(proxy, to: selection)
                }
                .onChange(of: monitor.portSelection) { _, selection in
                    scroll(proxy, to: selection)
                }
            }
        }
    }

    @ViewBuilder private var header: some View {
        let isAdminOn = monitor.systemAccess == .on
        if monitor.tab == .ports {
            PortColumnHeader(isAdminOn: isAdminOn)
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

    private func scroll<ID: Hashable>(_ proxy: ScrollViewProxy, to id: ID?) {
        guard let id, !monitor.isPointerInList else { return }
        proxy.scrollTo(id)
    }

    @ViewBuilder private var emptyState: some View {
        let isEmpty = monitor.tab == .ports ? monitor.portRows.isEmpty : monitor.rows.isEmpty
        if !isEmpty {
            EmptyView()
        } else if monitor.tab == .network, let error = monitor.networkError {
            VStack(spacing: 8) {
                Text(error).font(.system(size: 12)).foregroundStyle(Palette.sectionLabel)
                Button("Try Again") { monitor.updateNetworkSampling() }
                    .buttonStyle(FlatButtonStyle())
            }
        } else if !monitor.hasSampled || (monitor.tab == .network && !monitor.hasSampledNetwork) {
            ProgressView(monitor.tab == .network ? "Measuring traffic…" : "Loading processes…")
                .controlSize(.small)
                .foregroundStyle(Palette.sectionLabel)
        } else if !monitor.query.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.title2)
                    .foregroundStyle(Palette.sectionLabel)
                VStack(spacing: 3) {
                    Text("No results for “\(monitor.query)”")
                        .font(PanelType.title)
                        .lineLimit(2)
                        .truncationMode(.middle)
                    Text(monitor.tab == .ports ? "Try a port, address, process name or PID" : "Try a name, app, user or PID")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Palette.sectionLabel)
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if let model {
                InspectorCard(model: model, monitor: monitor)
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : PanelMotion.reveal, value: monitor.selection != nil || monitor.portSelection != nil)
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

    var body: some View {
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
                .help(notice.text)
            } else {
                HStack(spacing: 10) {
                    ForEach(hints, id: \.label) { hint in
                        HStack(spacing: 4) {
                            if let key = hint.key { KeyCap(key: key) }
                            Text(hint.label)
                        }
                    }
                }
                .foregroundStyle(Palette.sectionLabel)
            }
            Spacer(minLength: 4)
            HStack(spacing: 4) {
                Button {
                    monitor.refreshNow()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Palette.sectionLabel)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(IconButtonStyle(cornerRadius: 14))
                .help("Refresh now (⌘R)")
                .accessibilityLabel("Refresh now")

                Button {
                    monitor.isShowingSettings = true
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Palette.sectionLabel)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(IconButtonStyle(cornerRadius: 14))
                .help("Settings (⌘,)")
                .accessibilityLabel("Settings")

                Button {
                    NSApp.terminate(nil)
                } label: {
                    Image(systemName: "power")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Palette.sectionLabel)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(IconButtonStyle(cornerRadius: 14))
                .keyboardShortcut("q")
                .help("Quit Dobby (⌘Q)")
                .accessibilityLabel("Quit Dobby")
            }
        }
        .font(PanelType.caption)
        .lineLimit(1)
        .padding(.leading, 5)
        .frame(height: 40)
    }

    private var hints: [(key: String?, label: String)] {
        if monitor.isExplainingSystemAccess { return [("esc", "Cancel"), ("↩", "Continue")] }
        if monitor.confirmingForceQuit != nil { return [("esc", "Cancel force quit")] }
        guard monitor.selectedTarget != nil else {
            if monitor.selection != nil || monitor.portSelection != nil { return [("esc", "Close")] }
            return [("↑↓", "Select"), monitor.query.isEmpty ? (nil, "Type to search") : ("esc", "Clear search")]
        }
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
        let target = monitor.selectedTarget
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
