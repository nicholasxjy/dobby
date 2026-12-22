import AppKit
import DobbyCore
import SwiftUI

/// Menu bar icon plus our own borderless panel backed by native macOS Liquid Glass (`NSGlassEffectView`).
@MainActor
final class StatusPanelController: NSObject, NSWindowDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let panel: StatusPanel
    private let hosting: NSHostingView<ContentView>
    private let glassView: NSGlassEffectView
    private let monitor: ProcessMonitor
    private let menuBarStats: MenuBarStatsSettings
    private let preferences = PreferencesSettings.shared
    private enum Shown: Equatable {
        case icon
        case readout(MenuBarSummary, MenuBarItems, highlighted: Bool)
    }
    /// Every image change redraws the status item on each display, so only replace it when this changes.
    private var shown: Shown?
    /// Tracks panel-open highlight state so the colored menu bar readout switches to crisp white.
    private var isHighlighted = false
    /// Clicking the icon while open first resigns the panel's key status; don't reopen on that same click.
    private var lastHidden = Date.distantPast
    /// Clicks in other apps, the desktop or the menu bar, while the panel is open.
    private var outsideClickMonitor: Any?
    private var accessibilityObserver: NSObjectProtocol?

    init(monitor: ProcessMonitor, theme: ThemeSettings, menuBarStats: MenuBarStatsSettings) {
        self.monitor = monitor
        self.menuBarStats = menuBarStats
        let hosting = NSHostingView(rootView: ContentView(monitor: monitor, theme: theme))
        let size = PanelChrome.size
        hosting.frame = NSRect(origin: .zero, size: size)
        hosting.autoresizingMask = [.width, .height]
        self.hosting = hosting

        let glassView = NSGlassEffectView(frame: NSRect(origin: .zero, size: size))
        glassView.style = .regular
        glassView.cornerRadius = PanelChrome.cornerRadius
        // Clip the glass rim as well as its content to the panel's continuous silhouette.
        glassView.wantsLayer = true
        glassView.layer?.cornerCurve = .continuous
        glassView.layer?.cornerRadius = PanelChrome.cornerRadius
        glassView.layer?.masksToBounds = true
        glassView.autoresizingMask = [.width, .height]
        self.glassView = glassView

        panel = StatusPanel(size: size)
        super.init()
        applyPanelContainer()
        panel.delegate = self
        panel.onCancel = { [weak self] in
            guard let self else { return }
            // The field editor can route Escape through AppKit instead of SwiftUI's shortcut.
            if self.monitor.canCancel { self.monitor.cancel() } else { self.hide() }
        }

        accessibilityObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.applyPanelContainer() }
        }

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(toggle)
            button.sendAction(on: .leftMouseDown)
        }
        observeMenuBarStats()
    }

    isolated deinit {
        if let accessibilityObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(accessibilityObserver)
        }
    }

    /// Uses native `NSGlassEffectView` normally and swaps directly to the opaque SwiftUI surface under Reduce Transparency.
    private func applyPanelContainer() {
        let reduceTransparency = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        if reduceTransparency {
            if glassView.contentView === hosting {
                glassView.contentView = nil
            }
            if panel.contentView !== hosting {
                hosting.frame = NSRect(origin: .zero, size: panel.frame.size)
                panel.contentView = hosting
            }
        } else {
            if glassView.contentView !== hosting {
                hosting.frame = glassView.bounds
                glassView.contentView = hosting
            }
            if panel.contentView !== glassView {
                glassView.frame = NSRect(origin: .zero, size: panel.frame.size)
                panel.contentView = glassView
            }
        }
        panel.invalidateShadow()
    }

    /// Re-renders the status item whenever the setting or the sampled totals change.
    private func observeMenuBarStats() {
        withObservationTracking {
            updateStatusItem()
        } onChange: { [weak self] in
            Task { @MainActor in self?.observeMenuBarStats() }
        }
    }

    private func updateStatusItem() {
        let items = preferences.menuBarItems
        let enabled = menuBarStats.isEnabled && !items.isEmpty
        monitor.showsMenuBarStats = enabled
        monitor.countsPortsInBackground = enabled && items.contains(.ports)
        monitor.flagsNewNetworkPorts = enabled && items.contains(.ports) && preferences.flagsNewNetworkPorts
        guard let button = statusItem.button else { return }
        let next: Shown = enabled ? .readout(monitor.menuBarSummary, items, highlighted: isHighlighted) : .icon
        guard next != shown else { return }
        shown = next
        if case .readout(let summary, let items, let highlighted) = next {
            statusItem.length = NSStatusItem.variableLength
            button.image = MenuBarReadout.image(for: summary, items: items, isHighlighted: highlighted)
            button.toolTip = summary.description
        } else {
            statusItem.length = NSStatusItem.squareLength
            button.image = MenuBarReadout.appIcon
            button.toolTip = nil
        }
    }

    @objc private func toggle() {
        if panel.isVisible {
            hide()
        } else if Date().timeIntervalSince(lastHidden) > 0.25 {
            show()
        }
    }

    private func show() {
        guard let button = statusItem.button, let buttonWindow = button.window else { return }
        let anchor = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        let bounds = (buttonWindow.screen ?? NSScreen.main)?.visibleFrame ?? anchor
        panel.setFrame(PanelPlacement.frame(for: panel.frame.size, under: anchor, within: bounds), display: false)
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
        isHighlighted = true
        button.highlight(true)
        updateStatusItem()
        // Resigning key alone misses clicks that don't change the key window (desktop, menu bar,
        // or when macOS declined to activate Dobby). Clicks inside Dobby never reach a global monitor.
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.hide() }
        }
        // The shadow follows the content's alpha, so recompute it once the rounded content has drawn.
        Task { @MainActor [panel] in panel.invalidateShadow() }
    }

    private func hide() {
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        isHighlighted = false
        statusItem.button?.highlight(false)
        updateStatusItem()
        lastHidden = Date()
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        outsideClickMonitor = nil
    }

    func windowDidResignKey(_ notification: Notification) {
        hide()
    }
}

final class StatusPanel: NSPanel {
    var onCancel: (() -> Void)?

    init(size: NSSize) {
        super.init(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        isMovable = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
    }

    // Borderless windows can't become key by default; the search field needs it.
    override var canBecomeKey: Bool { true }

    /// Forward unhandled Escape to the same back-navigation policy as the SwiftUI controls.
    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }
}
