import AppKit
import SwiftUI
import Observation
import AirStatKit

/// Appearance mode for the standalone Desktop Dashboard window.
public enum DashboardAppearanceMode: String, CaseIterable, Sendable {
    case system
    case dark
    case light

    var label: String {
        switch self {
        case .system: return "跟随系统"
        case .dark: return "深色"
        case .light: return "浅色"
        }
    }

    var icon: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .dark: return "moon.fill"
        case .light: return "sun.max.fill"
        }
    }

    var next: Self {
        switch self {
        case .system: return .dark
        case .dark: return .light
        case .light: return .system
        }
    }

    var nsAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .dark: return NSAppearance(named: .darkAqua)
        case .light: return NSAppearance(named: .aqua)
        }
    }
}

/// Ephemeral window-level state shared between `DashboardWindowController` and `DashboardView`.
@MainActor
@Observable
final class DashboardWindowState {
    var isPinned = false
    var appearanceMode: DashboardAppearanceMode = {
        if let raw = UserDefaults.standard.string(forKey: "AirStatsDashboardAppearance"),
           let mode = DashboardAppearanceMode(rawValue: raw) {
            return mode
        }
        return .system
    }()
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
            guard let self, let window = self.window else { return }
            let next = self.state.appearanceMode.next
            self.state.appearanceMode = next
            UserDefaults.standard.set(next.rawValue, forKey: "AirStatsDashboardAppearance")
            window.appearance = next.nsAppearance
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
        window.appearance = state.appearanceMode.nsAppearance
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
