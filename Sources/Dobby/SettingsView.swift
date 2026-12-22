import DobbyCore
import SwiftUI

/// Settings shown inside the panel in place of the list (gear button or ⌘,; Back or Esc returns).
struct SettingsView: View {
    let monitor: ProcessMonitor
    @Bindable var theme: ThemeSettings
    @Bindable private var menuBarStats = MenuBarStatsSettings.shared
    @Bindable private var preferences = PreferencesSettings.shared
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    private let launchAtLogin = LaunchAtLoginSettings.shared

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    appearance
                    menuBar
                    general
                    systemProcesses
                }
                .padding(12)
            }
            footer
        }
    }

    private var header: some View {
        let highContrast = contrast == .increased
        return ZStack {
            Text("Settings").font(.system(size: 13, weight: .semibold))
            HStack {
                Button {
                    monitor.isShowingSettings = false
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "chevron.left").font(.system(size: 11.5, weight: .semibold))
                        Text("Back")
                    }
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Palette.user)
                    .padding(.horizontal, 8)
                    .frame(height: 28)
                }
                .buttonStyle(IconButtonStyle())
                .help("Back (Esc)")
                Spacer()
                KeyCap(key: "esc")
                    .padding(.trailing, 4)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 44)
        .background(Palette.footerFill(reduceTransparency: reduceTransparency, highContrast: highContrast))
        .overlay(alignment: .bottom) { Hairline() }
    }

    // MARK: Sections

    private var appearance: some View {
        SettingsSection(title: "Appearance", symbol: "paintbrush.fill", color: Palette.ports) {
            PillSegments(
                options: AppTheme.allCases.map {
                    .init(value: $0, title: $0.title, symbol: $0.symbol, symbolColor: $0 == .light ? Palette.warningFill : ($0 == .dark ? Palette.ports : Palette.user))
                },
                selection: theme.theme,
                fillsWidth: true
            ) { theme.theme = $0 }
        }
    }

    private var menuBar: some View {
        SettingsSection(title: "Menu bar", symbol: "menubar.rectangle", color: Palette.user) {
            Card {
                Row {
                    LabeledSwitch(title: "Show live stats in menu bar", isOn: $menuBarStats.isEnabled)
                }
                if menuBarStats.isEnabled {
                    VStack(alignment: .leading, spacing: 10) {
                        preview
                        HStack(spacing: 5) {
                            Text("Items").foregroundStyle(.secondary)
                            Spacer(minLength: 4)
                            ItemToggle(item: .cpu, title: "CPU", symbol: "cpu", color: Palette.user, items: $preferences.menuBarItems)
                            ItemToggle(item: .memory, title: "Memory", symbol: "memorychip", color: Palette.memory, items: $preferences.menuBarItems)
                            ItemToggle(item: .ports, title: "Ports", symbol: "network", color: Palette.ports, items: $preferences.menuBarItems)
                            ItemToggle(item: .network, title: "Network", symbol: "arrow.up.arrow.down", color: Palette.networkUp, items: $preferences.menuBarItems)
                        }
                        .font(.system(size: 12))
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 12)
                }
                Hairline()
                Row(detail: "Wraps the ports count in an amber pill when a process starts listening on the network.") {
                    LabeledSwitch(title: "Flag new LAN ports", isOn: $preferences.flagsNewNetworkPorts)
                }
                .disabled(!menuBarStats.isEnabled || !preferences.menuBarItems.contains(.ports))
            }
        }
    }

    /// Renders the exact colored non-template MenuBarReadout image so Settings matches the real menu bar.
    private var preview: some View {
        HStack {
            Text("Preview")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
            Spacer()
            if preferences.menuBarItems.isEmpty {
                HStack(spacing: 4) {
                    Image(nsImage: MenuBarReadout.appIcon)
                        .renderingMode(.template)
                        .foregroundStyle(.primary)
                    Text("Icon only")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            } else {
                Image(nsImage: MenuBarReadout.image(for: monitor.menuBarSummary, items: preferences.menuBarItems))
                    .interpolation(.high)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.surfaceMuted))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 0.75))
        .accessibilityLabel("Menu bar preview: \(monitor.menuBarSummary.description)")
    }

    private struct ItemToggle: View {
        let item: MenuBarItems
        let title: String
        let symbol: String
        let color: Color
        @Binding var items: MenuBarItems
        @StateObject private var hover = HoverFlag()

        var body: some View {
            let isOn = items.contains(item)
            Button {
                if isOn { items.remove(item) } else { items.insert(item) }
            } label: {
                HStack(spacing: 3.5) {
                    Image(systemName: symbol).font(.system(size: 9.5, weight: .semibold))
                    Text(title)
                }
                .font(.system(size: 10.8, weight: .semibold))
                .foregroundStyle(isOn ? Palette.tintedLabel(color) : Palette.sectionLabel)
                .padding(.horizontal, 7.5)
                .frame(height: 23)
                .background(Capsule().fill(isOn ? Palette.tintedFill(color) : hover.isHovered ? Palette.hover : .clear))
                .overlay(Capsule().strokeBorder(isOn ? color.opacity(0.35) : Palette.border, lineWidth: 0.75))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .onHover { hover.isHovered = $0 }
            .accessibilityAddTraits(isOn ? [.isSelected] : [])
        }
    }

    private var general: some View {
        SettingsSection(title: "General", symbol: "slider.horizontal.3", color: Palette.memory) {
            Card {
                Row {
                    VStack(alignment: .leading, spacing: 5) {
                        LabeledSwitch(title: "Launch at login", isOn: Binding(
                            get: { launchAtLogin.state != .off },
                            set: { enabled in
                                if let notice = launchAtLogin.setEnabled(enabled) { monitor.show(notice.text, isError: notice.isError) }
                            }
                        ))
                        if launchAtLogin.state == .needsApproval {
                            HStack(spacing: 6) {
                                Label("Waiting for approval", systemImage: "exclamationmark.triangle.fill")
                                    .foregroundStyle(Palette.warning)
                                Button("Open Login Items…") { launchAtLogin.openLoginItems() }
                                    .buttonStyle(.link)
                            }
                            .font(.system(size: 11))
                        }
                    }
                }
                Hairline()
                Row {
                    HStack {
                        Text("Refresh every")
                        Spacer()
                        PillSegments(
                            options: RefreshInterval.allCases.map { .init(value: $0, title: "\($0.seconds) s") },
                            selection: preferences.refreshInterval,
                            height: 26,
                            usesPlate: false
                        ) { interval in
                            preferences.refreshInterval = interval
                            monitor.refreshIntervalChanged()
                        }
                        .fixedSize()
                    }
                }
            }
        }
    }

    private var systemProcesses: some View {
        SettingsSection(title: "System processes", symbol: "lock.shield.fill", color: Palette.warningFill) {
            Card {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .center, spacing: 8) {
                        Circle()
                            .fill(helperDotColor)
                            .frame(width: 7, height: 7)
                        Text("Admin helper: \(Text(helperState).fontWeight(.semibold))")
                            .font(.system(size: 12.5))
                        Spacer()
                        if monitor.systemAccess == .on {
                            Button("Stop Helper") {
                                monitor.showMineOnly()
                            }
                            .buttonStyle(FlatButtonStyle())
                        } else if monitor.systemAccess == .off {
                            Button("Enable…") {
                                monitor.isShowingSettings = false
                                monitor.requestAllUsers()
                            }
                            .buttonStyle(FlatButtonStyle(tint: Palette.ports, soft: true))
                        }
                    }
                    Text("Starts when you choose All users. Runs as root only until you switch back or quit Dobby. launchd, kernel_task, WindowServer and loginwindow can never be ended.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var helperDotColor: Color {
        switch monitor.systemAccess {
        case .on: Palette.memory
        case .requesting: Palette.warningFill
        case .off, .explaining: Palette.neutralBar
        }
    }

    private var helperState: String {
        switch monitor.systemAccess {
        case .on: "Running"
        case .requesting: "Starting…"
        case .off, .explaining: "Off"
        }
    }

    private var footer: some View {
        let highContrast = contrast == .increased
        return HStack(spacing: 8) {
            if let notice = monitor.notice {
                Label {
                    Text(notice.text).foregroundStyle(notice.isError ? Palette.critical : .primary)
                } icon: {
                    Image(systemName: notice.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(notice.isError ? Palette.critical : Palette.memory)
                }
                .font(.system(size: 11))
                .lineLimit(1)
                .truncationMode(.middle)
            } else {
                Text("Dobby \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev")")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                NSApp.terminate(nil)
            } label: {
                HStack(spacing: 6) {
                    Text("Quit Dobby")
                    Text("⌘Q").foregroundStyle(.secondary)
                }
            }
            .buttonStyle(FlatButtonStyle())
            .keyboardShortcut("q")
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .frame(height: 40)
        .background(Palette.footerFill(reduceTransparency: reduceTransparency, highContrast: highContrast))
        .overlay(alignment: .top) { Hairline() }
    }
}

// MARK: - Layout pieces

private struct SettingsSection<Content: View>: View {
    let title: String
    let symbol: String
    let color: Color
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                SquircleIconBadge(symbol: symbol, color: color, size: 17, symbolSize: 9)
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Palette.sectionLabel)
                    .accessibilityAddTraits(.isHeader)
            }
            .padding(.leading, 3)
            content
        }
    }
}

private struct Card<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: PanelChrome.cardCornerRadius, style: .continuous)
        VStack(alignment: .leading, spacing: 0) { content }
            .background(shape.fill(Palette.cardFill(reduceTransparency: reduceTransparency, highContrast: contrast == .increased)))
            .overlay(shape.strokeBorder(Palette.hairline, lineWidth: 0.75))
    }
}

/// A title with a small switch at the trailing edge.
private struct LabeledSwitch: View {
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        HStack {
            Text(title)
            Spacer(minLength: 8)
            Toggle(title, isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
        }
    }
}

private struct Row<Content: View>: View {
    var detail: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            content
                .font(.system(size: 12.5))
            if let detail {
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.trailing, 44)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
