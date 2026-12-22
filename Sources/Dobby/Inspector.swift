import AppKit
import DobbyCore
import SwiftUI

/// What the details card shows for the selected process or port.
struct InspectorModel {
    struct Stat {
        let label: String
        let value: String
        var isWarning = false
    }

    enum NoteStyle {
        case path, plain, warning, critical
    }

    enum Action {
        case reveal(String)
        case openInBrowser(UInt16)
        case copy(label: String, text: String)
    }

    let identity: ProcessIdentity?
    let name: String
    let icon: NSImage
    let title: String
    let subtitle: String
    let stats: [Stat]
    let path: String?
    let note: String
    let noteStyle: NoteStyle
    let isProtected: Bool
    let isConfirmingForceQuit: Bool
    let actions: [Action]
}

extension InspectorModel {
    init(process row: ProcessUsage, metric: Metric, icon: NSImage, ports: [PortBinding], isProtected: Bool, isConfirming: Bool) {
        let cpuHeat = Heat.forValue(row.cpuPercent, metric: .cpu)
        let memoryHeat = Heat.forValue(Double(row.memoryBytes), metric: .memory)
        var subtitle = "PID \(row.pid)"
        if let app = row.owningAppName { subtitle += " · part of \(app)" }
        var actions: [Action] = []
        if let path = row.path { actions.append(.reveal(row.appBundlePath ?? path)) }
        actions.append(.copy(label: "Copy PID", text: String(row.pid)))
        let stats: [Stat] = if metric == .network {
            [
                Stat(label: "Upload", value: row.network.map { UsageFormat.rate($0.upload) } ?? "—"),
                Stat(label: "Download", value: row.network.map { UsageFormat.rate($0.download) } ?? "—"),
                Stat(label: "CPU", value: UsageFormat.percent(row.cpuPercent), isWarning: cpuHeat != .normal),
                Stat(label: "Memory", value: UsageFormat.bytes(row.memoryBytes), isWarning: memoryHeat != .normal),
            ]
        } else {
            [
                Stat(label: "CPU", value: UsageFormat.percent(row.cpuPercent), isWarning: cpuHeat != .normal),
                Stat(label: "Memory", value: UsageFormat.bytes(row.memoryBytes), isWarning: memoryHeat != .normal),
                Stat(label: "User", value: row.ownerName ?? "—"),
                Stat(label: "Ports", value: ports.isEmpty ? "None" : ports.map { ":\($0.port)" }.joined(separator: " ")),
            ]
        }
        self.init(
            identity: row.identity,
            name: row.name,
            icon: icon,
            title: row.name,
            subtitle: subtitle,
            stats: stats,
            path: isConfirming ? nil : row.path,
            note: isConfirming ? "Sends SIGKILL right away. Unsaved work in \(row.name) is lost." : row.path ?? "Executable path unavailable",
            noteStyle: isConfirming ? .critical : .path,
            isProtected: isProtected,
            isConfirmingForceQuit: isConfirming,
            actions: actions
        )
    }

    init(port binding: PortBinding, icon: NSImage, otherPorts: [PortBinding], isProtected: Bool, isConfirming: Bool) {
        let isNetwork = binding.isNetworkReachable
        let others = otherPorts.map { ":\($0.port)" }
        let note: String
        if isConfirming {
            note = "Sends SIGKILL to \(binding.name)." + (others.isEmpty ? "" : " \(others.joined(separator: ", ")) closes too.")
        } else if isNetwork {
            note = "Other devices on your network can connect. Closing it quits \(binding.name)."
        } else {
            note = "Only apps on this Mac can connect. Closing it quits \(binding.name)."
        }
        var actions: [Action] = []
        if binding.proto == .tcp {
            actions.append(.openInBrowser(binding.port))
        } else if let path = binding.path {
            actions.append(.reveal(binding.appBundlePath ?? path))
        }
        actions.append(.copy(label: "Copy Port", text: String(binding.port)))
        self.init(
            identity: binding.identity,
            name: binding.name,
            icon: icon,
            title: "Port \(binding.port) · \(binding.proto.rawValue.uppercased())",
            subtitle: "Held by \(binding.name) · PID \(binding.pid)",
            stats: [
                Stat(label: "Reach", value: isNetwork ? "LAN" : "This Mac", isWarning: isNetwork),
                Stat(label: "Address", value: binding.addresses.map { $0 == "*" ? "All" : $0 }.joined(separator: ", ")),
                Stat(label: "User", value: binding.ownerName ?? "—"),
                Stat(label: "Also holds", value: others.isEmpty ? "None" : others.joined(separator: " ")),
            ],
            path: nil,
            note: note,
            noteStyle: isConfirming ? .critical : isNetwork ? .warning : .plain,
            isProtected: isProtected,
            isConfirmingForceQuit: isConfirming,
            actions: actions
        )
    }
}

/// Docked under the list: what's selected, its numbers, and how to end it.
struct InspectorCard: View {
    let model: InspectorModel
    let monitor: ProcessMonitor

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                AppIcon(image: model.icon, size: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text(model.title)
                        .font(PanelType.title)
                        .help(model.title)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(model.subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(Palette.sectionLabel)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 4)
                Button {
                    monitor.selection = nil
                    monitor.portSelection = nil
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Palette.sectionLabel)
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(Palette.fill))
                }
                .buttonStyle(IconButtonStyle(cornerRadius: 11))
                .help("Close (Esc)")
                .accessibilityLabel("Close details")
            }

            HStack(alignment: .top, spacing: 8) {
                ForEach(model.stats, id: \.label) { stat in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(stat.label)
                            .font(PanelType.caption)
                            .foregroundStyle(Palette.sectionLabel)
                        Text(stat.value)
                            .font(PanelType.value)
                            .foregroundStyle(stat.isWarning ? Palette.warning : .primary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .help("\(stat.label): \(stat.value)")
                }
            }

            noteBanner

            if model.identity == nil {
                Text("Process identity unavailable. Wait for the list to refresh before quitting it.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Palette.sectionLabel)
            } else if model.isProtected {
                Label("Protected: ending \(model.name) would crash macOS or log you out.", systemImage: "lock.fill")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Palette.sectionLabel)
                    .lineLimit(2)
                    .padding(.horizontal, 9)
                    .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Palette.fill))
            } else {
                HStack(spacing: 6) {
                    ForEach(Array(model.actions.enumerated()), id: \.offset) { _, action in
                        actionButton(action)
                    }
                    Spacer(minLength: 6)
                    Button("Quit") {
                        if let identity = model.identity { monitor.quit(identity: identity, name: model.name) }
                    }
                    .buttonStyle(FlatButtonStyle())
                    .help("Quit normally; apps can save their data first (⌘⌫)")
                    Button(model.isConfirmingForceQuit ? "Confirm Force Quit" : "Force Quit") {
                        if let identity = model.identity { monitor.forceQuit(identity: identity, name: model.name) }
                    }
                    .buttonStyle(FlatButtonStyle.forceQuit(confirming: model.isConfirmingForceQuit))
                    .disabled(!ProcessIdentity.supportsSignals)
                    .help(ProcessIdentity.supportsSignals
                          ? "End the process immediately; unsaved data is lost (⌥⌘⌫, press twice)"
                          : "Safe process signals require macOS 15 or later")
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.fill)
        .overlay(alignment: .top) { Hairline() }
    }

    @ViewBuilder private var noteBanner: some View {
        switch model.noteStyle {
        case .critical:
            Label(model.note, systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Palette.critical)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 9)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Palette.criticalSoft))
        case .warning:
            Label(model.note, systemImage: "info.circle")
                .font(.system(size: 11))
                .foregroundStyle(Palette.warning)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 9)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Palette.warningSoft))
        case .plain:
            Text(model.note)
                .font(.system(size: 11))
                .foregroundStyle(Palette.sectionLabel)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .help(model.note)
        case .path:
            HStack(spacing: 6) {
                Text(model.note)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(Palette.sectionLabel)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let path = model.path {
                    Button {
                        Pasteboard.copy(path)
                        monitor.show("Path copied", isError: false)
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 10))
                            .foregroundStyle(Palette.sectionLabel)
                            .frame(width: 20, height: 20)
                    }
                    .buttonStyle(IconButtonStyle(cornerRadius: 4))
                    .help("Copy executable path")
                    .accessibilityLabel("Copy executable path")
                }
            }
            .help(model.note)
        }
    }

    private func actionButton(_ action: InspectorModel.Action) -> some View {
        let (symbol, help): (String, String) = switch action {
        case .reveal: ("folder", "Show in Finder")
        case .openInBrowser(let port): ("arrow.up.forward.square", "Open localhost:\(port) in the browser")
        case .copy(let label, _): ("doc.on.doc", label)
        }
        return Button {
            switch action {
            case .reveal(let path): Finder.reveal(path)
            case .openInBrowser(let port):
                if let url = URL(string: "http://localhost:\(port)") { NSWorkspace.shared.open(url) }
            case .copy(let label, let text):
                Pasteboard.copy(text)
                monitor.show("\(label.replacingOccurrences(of: "Copy ", with: "")) copied", isError: false)
            }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Palette.sectionLabel)
                .frame(width: 30, height: 28)
        }
        .buttonStyle(IconButtonStyle(cornerRadius: 10, backing: Palette.raised))
        .help(help)
        .accessibilityLabel(help)
    }
}
