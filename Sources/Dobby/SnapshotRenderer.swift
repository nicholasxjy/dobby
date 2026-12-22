import AppKit
import DobbyCore
import SwiftUI

/// Development aid: `DOBBY_SNAPSHOT=out.png Dobby` renders the panel to a PNG and exits.
/// Optional: DOBBY_SNAPSHOT_TAB=memory|ports|network|all-users|settings|menubar|menubar-alert|menubar-highlight (menubar: the status item readout instead of
/// the panel; menubar-alert: the same with high memory pressure and a new LAN port; menubar-highlight: highlighted pressed state),
/// DOBBY_SNAPSHOT_SELECT=<row index or name>, DOBBY_SNAPSHOT_THEME=system|light|dark, DOBBY_SNAPSHOT_WAIT=<seconds before capture>.
@MainActor
enum SnapshotRenderer {
    /// Returns true when a snapshot was requested (the app exits once it's written).
    static func runIfRequested() -> Bool {
        let env = Foundation.ProcessInfo.processInfo.environment
        guard let output = env["DOBBY_SNAPSHOT"] else { return false }

        if let theme = env["DOBBY_SNAPSHOT_THEME"].flatMap(AppTheme.init(rawValue:)) {
            ThemeSettings.shared.persists = false
            ThemeSettings.shared.theme = theme
        }
        let monitor = ProcessMonitor()
        switch env["DOBBY_SNAPSHOT_TAB"] {
        case "memory": monitor.tab = .memory
        case "ports": monitor.tab = .ports
        case "network": monitor.tab = .network
        case "all-users": monitor.requestAllUsers()
        case "settings":
            monitor.showsMenuBarStats = true
            monitor.isShowingSettings = true
        case "menubar":
            monitor.showsMenuBarStats = true
            monitor.countsPortsInBackground = true
            Task {
                try? await Task.sleep(for: .seconds(env["DOBBY_SNAPSHOT_WAIT"].flatMap(Double.init) ?? 2.6))
                writeMenuBar(monitor.menuBarSummary, to: output)
            }
            return true
        case "menubar-alert":
            let memory = MemoryStats(usedBytes: 56 << 30, totalBytes: 64 << 30, appBytes: 0, wiredBytes: 0, compressedBytes: 0, pressure: .warning)
            writeMenuBar(MenuBarSummary(cpu: 0.89, memory: memory, portCount: 40, newNetworkPorts: ["python3 :8080"], network: NetworkRate(upload: 24 * 1024, download: 1.5 * 1024 * 1024)), to: output)
            return true
        case "menubar-highlight":
            let memory = MemoryStats(usedBytes: 36 << 30, totalBytes: 64 << 30, appBytes: 0, wiredBytes: 0, compressedBytes: 0, pressure: .normal)
            writeMenuBar(MenuBarSummary(cpu: 0.22, memory: memory, portCount: 27, network: NetworkRate(upload: 21 * 1024, download: 457 * 1024)), to: output, highlighted: true)
            return true
        default: break
        }
        monitor.start()

        Task {
            // Longer waits let the history graphs fill in.
            try? await Task.sleep(for: .seconds(env["DOBBY_SNAPSHOT_WAIT"].flatMap(Double.init) ?? 2.6))
            if let select = env["DOBBY_SNAPSHOT_SELECT"] {
                // A row index, or the first row whose name contains the text.
                let index = Int(select) ?? (monitor.tab == .ports
                    ? monitor.portRows.firstIndex { $0.name.localizedCaseInsensitiveContains(select) }
                    : monitor.rows.firstIndex { $0.name.localizedCaseInsensitiveContains(select) }) ?? -1
                if monitor.tab == .ports, monitor.portRows.indices.contains(index) {
                    monitor.portSelection = monitor.portRows[index].id
                } else if monitor.tab != .ports, monitor.rows.indices.contains(index) {
                    monitor.selection = monitor.rows[index].identity
                }
            }
            try? await Task.sleep(for: .milliseconds(400))

            let root = ContentView(monitor: monitor, theme: ThemeSettings.shared)
                .environment(\.rendersOffscreenSnapshot, true)
            let hosting = NSHostingView(rootView: root)
            hosting.frame = NSRect(origin: .zero, size: PanelChrome.size)
            let window = NSWindow(contentRect: hosting.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.isOpaque = false
            window.backgroundColor = .clear
            window.contentView = hosting
            hosting.layoutSubtreeIfNeeded()
            try? await Task.sleep(for: .milliseconds(500))

            guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { exit(1) }
            hosting.cacheDisplay(in: hosting.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: output))
            exit(0)
        }
        return true
    }

    /// The menu bar readout rendered as on a light, dark, or highlighted menu bar, at 2x.
    private static func writeMenuBar(_ summary: MenuBarSummary, to output: String, highlighted: Bool = false) {
        let isDark = (NSApp.appearance ?? NSApp.effectiveAppearance).bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let readout = MenuBarReadout.image(for: summary, items: PreferencesSettings.shared.menuBarItems, isHighlighted: highlighted)
        let padding: CGFloat = 10
        let size = NSSize(width: readout.size.width + padding * 2, height: 26)
        let scale: CGFloat = 2
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0
        ) else { exit(1) }
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let bg = highlighted
            ? NSColor(srgbRed: 0.12, green: 0.42, blue: 0.96, alpha: 1)
            : (isDark ? NSColor(white: 0.16, alpha: 1) : NSColor(white: 0.93, alpha: 1))
        bg.setFill()
        NSRect(origin: .zero, size: size).fill()
        if highlighted {
            let pill = NSRect(x: padding - 5, y: 2, width: readout.size.width + 10, height: size.height - 4)
            NSColor.white.withAlphaComponent(0.22).setFill()
            NSBezierPath(roundedRect: pill, xRadius: 5, yRadius: 5).fill()
        }
        let drawable: NSImage
        if readout.isTemplate {
            let tintColor: NSColor = (highlighted || isDark) ? .white : NSColor(white: 0.08, alpha: 1)
            drawable = NSImage(size: readout.size, flipped: false) { rect in
                readout.draw(in: rect)
                tintColor.set()
                rect.fill(using: .sourceAtop)
                return true
            }
        } else {
            drawable = readout
        }
        NSAppearance(named: isDark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance {
            drawable.draw(at: NSPoint(x: padding, y: (size.height - readout.size.height) / 2), from: .zero, operation: .sourceOver, fraction: 1)
        }
        NSGraphicsContext.restoreGraphicsState()
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: output))
        exit(0)
    }
}
