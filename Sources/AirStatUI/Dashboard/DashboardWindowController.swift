import AppKit
import SwiftUI
import Observation
import AirStatKit

/// Ephemeral window-level state shared between `DashboardWindowController` and `DashboardView`.
@MainActor
@Observable
final class DashboardWindowState {
    var isPinned = false
    @ObservationIgnored var togglePin: (() -> Void)?
    @ObservationIgnored var cycleAppearance: (() -> Void)?
}

/// Hosts the standalone, resizable Frosted-Glass Bento Desktop Dashboard window.
///
/// Zero background cost when closed: closing the window tears down its SwiftUI
/// hosting tree and notifies `MetricsEngine` so sampling returns immediately to
/// ultra-low-power menu-bar idle.
@MainActor
public final class DashboardWindowController: NSObject, NSWindowDelegate {

    public var onVisibilityChange: ((Bool) -> Void)?
    public var onRequestSettings: (() -> Void)?

    private let engine: MetricsEngine
    private let settings: SettingsStore
    private var window: NSWindow?
    private var state = DashboardWindowState()

    public private(set) var isVisible = false {
        didSet {
            guard isVisible != oldValue else { return }
            onVisibilityChange?(isVisible)
        }
    }

    public init(engine: MetricsEngine, settings: SettingsStore) {
        self.engine = engine
        self.settings = settings
        super.init()
    }

    /// Applies the persisted `AppearanceMode` to the entire application (`NSApp.appearance`)
    /// so the Desktop Dashboard, Menu Bar Panel, Desktop Widget, and Settings stay in sync.
    public static func applyAppearance(_ mode: AppearanceMode) {
        switch mode {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }

    public func show() {
        isVisible = true
        let w = existingOrNewWindow()
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }

    public func toggle() {
        if isVisible, let window, window.isVisible {
            close()
        } else {
            show()
        }
    }

    public func close() {
        window?.close()
    }

    private func existingOrNewWindow() -> NSWindow {
        if let window { return window }

        state.togglePin = { [weak self] in
            guard let self, let window = self.window else { return }
            self.state.isPinned.toggle()
            window.level = self.state.isPinned ? .floating : .normal
        }

        state.cycleAppearance = { [weak self] in
            guard let self else { return }
            let current = self.settings.settings.general.appearance
            let next: AppearanceMode = {
                switch current {
                case .system: return .dark
                case .dark: return .light
                case .light: return .system
                }
            }()
            self.settings.update { $0.general.appearance = next }
            Self.applyAppearance(next)
        }

        let root = DashboardView(engine: engine, settings: settings, windowState: state)
            .environment(\.panelActions, PanelActions(
                openSettings: { [weak self] in self?.onRequestSettings?() },
                quit: { NSApp.terminate(nil) },
                dismiss: { [weak self] in self?.close() }
            ))
            .environment(\.metricFormatter, MetricFormatter(settings: settings.settings.general))

        let hosting = NSHostingView(rootView: root)
        hosting.translatesAutoresizingMaskIntoConstraints = true
        hosting.autoresizingMask = [.width, .height]

        let rect = NSRect(x: 0, y: 0, width: 1120, height: 904)
        let window = NSWindow(
            contentRect: rect,
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "AirStats 仪表盘"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.minSize = NSSize(width: 960, height: 700)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.isReleasedWhenClosed = false
        window.level = state.isPinned ? .floating : .normal
        window.collectionBehavior = [.fullScreenAuxiliary]
        window.delegate = self

        // Single hardware-accelerated frosted-glass backdrop for the entire window
        // (individual Bento cards use lightweight gradient mist — zero nested blur passes).
        let backdrop = NSVisualEffectView(frame: rect)
        backdrop.material = .hudWindow
        backdrop.blendingMode = .behindWindow
        backdrop.state = .active
        backdrop.autoresizingMask = [.width, .height]
        hosting.frame = backdrop.bounds
        backdrop.addSubview(hosting)
        window.contentView = backdrop

        if !window.setFrameUsingName("AirStatsDashboardWindow") {
            window.center()
        }
        window.setFrameAutosaveName("AirStatsDashboardWindow")

        self.window = window
        return window
    }

    public func windowWillClose(_ notification: Notification) {
        window?.delegate = nil
        window?.contentView = nil
        window = nil
        isVisible = false
    }
}
