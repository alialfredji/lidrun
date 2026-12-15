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
        // Debugging: LidrunMenu --jump <text>  goes to the session whose title, folder or id contains <text>.
        if let i = a.firstIndex(of: "--jump"), a.count > i + 1 {
            _ = NSApplication.shared
            let q = a[i + 1].lowercased()
            guard let runs = (try? DaemonClient.send(DaemonRequest(op: "status"), timeout: 2))?.status?.runs else {
                print("background service not running"); exit(1)
            }
            let run = runs.first { r in
                [SessionTitles.shared.title(for: r), r.cwd, r.sessionID].compactMap { $0?.lowercased() }.contains { $0.contains(q) }
            }
            guard let run else { print("no session matches \(q)"); exit(1) }
            let title = SessionTitles.shared.title(for: run)
            print("session \(run.sessionID.prefix(8)) title=\(title ?? "none") tty=\(run.pid.flatMap(ProcessTree.tty) ?? "none")")
            MainActor.assumeIsolated {
                if let app = AgentJump.hostApp(for: run) { print("host \(app.localizedName ?? "?") \(app.bundleIdentifier ?? "")") }
                AgentJump.show(run)
            }
            RunLoop.main.run(until: Date().addingTimeInterval(4))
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

    /// lidrun:// links, used by the Raycast extension:
    ///   lidrun://jump?id=<agent id>   go to that agent's tab
    ///   lidrun://settings[?page=agents]
    ///   lidrun://allow-tab-switching  ask for Accessibility
    func application(_ application: NSApplication, open urls: [URL]) {
        MainActor.assumeIsolated { for url in urls { LinkHandler.handle(url) } }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        MainActor.assumeIsolated { Windows.shared.showDefault() }
        return false
    }
}

@MainActor
enum LinkHandler {
    static func handle(_ url: URL) {
        guard url.scheme == "lidrun" else { return }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ k: String) -> String? { items.first { $0.name == k }?.value }
        switch url.host ?? "" {
        case "jump":
            guard let id = value("id"),
                  let run = (try? DaemonClient.send(DaemonRequest(op: "status"), timeout: 2))?.status?.runs.first(where: { $0.id == id })
            else { return }
            AgentJump.show(run)
        case "settings":
            Windows.shared.showSettings(value("page").flatMap(SettingsPage.init(rawValue:)) ?? .general)
        case "allow-tab-switching":
            AgentJump.askForAccessibility()
        default:
            Windows.shared.showDefault()
        }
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
    @AppStorage("showAgentCount") private var showCount = true

    var working: Int { model.status?.runs.filter { $0.status == .working }.count ?? 0 }
    var needsYou: Bool { model.status?.runs.contains { $0.status == .waiting } ?? false }

    var body: some Scene {
        MenuBarExtra {
            Panel(model: model)
        } label: {
            Image(nsImage: MenuIcon.image(iconKind))
            if showCount, needsYou { Image(systemName: "hand.raised.fill") }
            if showCount, working > 0 { Text("\(working)") }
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
