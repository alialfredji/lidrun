import SwiftUI
import AppKit
import LidrunCore

@main
enum Entry {
    static func main() {
        let a = CommandLine.arguments
        if let i = a.firstIndex(of: "--demo-window"), a.count > i + 1 {
            MainActor.assumeIsolated { Demo.show(scene: a[i + 1]) }
            return
        }
        // One copy only. A second launch (double-click in Finder) asks the running one to show itself.
        let me = ProcessInfo.processInfo.processIdentifier
        let bundleID = Bundle.main.bundleIdentifier ?? "com.lidrun.menu"
        if NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).contains(where: { $0.processIdentifier != me }) {
            DistributedNotificationCenter.default().postNotificationName(.lidrunShow, object: nil, userInfo: nil, deliverImmediately: true)
            return
        }
        LidrunMenuApp.main()
    }
}

extension Notification.Name {
    static let lidrunShow = Notification.Name("com.lidrun.show")
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ n: Notification) {
        NSApp.setActivationPolicy(.accessory)
        MainActor.assumeIsolated {
            _ = Model.shared
            let model = Model.shared
            let needsSetup = !UserDefaults.standard.bool(forKey: "onboarded") || !model.daemonInstalled || !model.inApplications
            if needsSetup { Windows.shared.showWelcome() }
        }
        DistributedNotificationCenter.default().addObserver(forName: .lidrunShow, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { Windows.shared.showDefault() }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        MainActor.assumeIsolated { Windows.shared.showDefault() }
        return false
    }
}

/// Owns the Settings and Welcome windows. The app shows a Dock icon only while one is open.
@MainActor
final class Windows: NSObject, NSWindowDelegate {
    static let shared = Windows()
    private var settings: NSWindow?
    private var welcome: NSWindow?

    func showDefault() {
        if !UserDefaults.standard.bool(forKey: "onboarded") { showWelcome() } else { showSettings() }
    }

    func showSettings(_ page: SettingsPage = .general) {
        if let w = settings {
            w.contentViewController = NSHostingController(rootView: SettingsView(model: .shared, page: page))
            present(w); return
        }
        let w = Self.makeSettingsWindow(model: .shared, page: page)
        w.delegate = self
        settings = w
        present(w)
    }

    func showWelcome() {
        if let w = welcome { present(w); return }
        let w = Self.makeWelcomeWindow(model: .shared) { [weak self] in self?.welcome?.close() }
        w.delegate = self
        welcome = w
        present(w)
    }

    static func makeSettingsWindow(model: Model, page: SettingsPage) -> NSWindow {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 740, height: 620),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                         backing: .buffered, defer: false)
        w.contentViewController = NSHostingController(rootView: SettingsView(model: model, page: page))
        w.title = "lidrun Settings"
        w.toolbarStyle = .unified
        w.isReleasedWhenClosed = false
        w.setContentSize(NSSize(width: 740, height: 620))
        w.center()
        w.setFrameAutosaveName("lidrun.settings")
        return w
    }

    static func makeWelcomeWindow(model: Model, close: @escaping () -> Void) -> NSWindow {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 600),
                         styleMask: [.titled, .closable, .fullSizeContentView],
                         backing: .buffered, defer: false)
        w.contentViewController = NSHostingController(rootView: WelcomeView(model: model, close: close))
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.isMovableByWindowBackground = true
        w.isReleasedWhenClosed = false
        w.center()
        return w
    }

    private func present(_ w: NSWindow) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }

    nonisolated func windowWillClose(_ n: Notification) {
        MainActor.assumeIsolated {
            guard let closing = n.object as? NSWindow else { return }
            if closing === welcome { welcome = nil }
            if closing === settings { settings = nil }
            if settings == nil && welcome == nil { NSApp.setActivationPolicy(.accessory) }
        }
    }
}

struct LidrunMenuApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @ObservedObject private var model = Model.shared

    var body: some Scene {
        MenuBarExtra {
            Panel(model: model)
        } label: {
            Image(nsImage: MenuIcon.image(iconKind))
        }
        .menuBarExtraStyle(.window)
    }

    var iconKind: MenuIcon.Kind {
        switch model.mood {
        case .holding: return .holding
        case .off, .disconnected: return .off
        case .idle, .blocked: return .idle
        }
    }
}
