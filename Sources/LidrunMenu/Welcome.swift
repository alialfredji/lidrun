import SwiftUI
import AppKit
import LidrunCore

/// First-run window: one list of steps, each with its own button, plus "Set up everything".
struct WelcomeView: View {
    @ObservedObject var model: Model
    var close: () -> Void = {}

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 6) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 88, height: 88)
                Text("Welcome to lidrun").font(.system(size: 24, weight: .bold))
                Text("Close your MacBook and your agents keep working.\nWhen they're done, the Mac goes to sleep.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 28).padding(.bottom, 8)

            VStack(spacing: 10) {
                if !model.inApplications {
                    Card {
                        StepRow(symbol: "folder.fill", tint: .blue, title: "Move lidrun to Applications",
                                detail: "Hooks point at the app, so it should live in Applications.",
                                state: .action("Move")) { model.moveToApplications() }
                    }
                }
                Card {
                    StepRow(symbol: "gearshape.2.fill", tint: .gray, title: "Background service",
                            detail: "Listens to your agents and keeps the Mac awake while they work.",
                            state: model.daemonInstalled && model.status != nil ? .done("Running")
                                : busyOr("daemon", .action("Turn on"))) { model.startService() }
                    ForEach(AgentKind.allCases, id: \.self) { k in
                        let s = model.setups[k] ?? AgentSetup(present: false, hooks: 0)
                        CardDivider()
                        StepRow(symbol: k == .claude ? "sparkle" : "chevron.left.forwardslash.chevron.right",
                                tint: k == .claude ? .orange : .teal,
                                title: "Connect \(k.displayName)",
                                detail: agentDetail(k, s),
                                state: s.connected ? .done("Connected") : !s.present ? .unavailable("Not on this Mac")
                                    : busyOr("agent-\(k.rawValue)", .action("Connect"))) { model.connect(k) }
                    }
                    CardDivider()
                    StepRow(symbol: "laptopcomputer", tint: .indigo, title: "Lid-closed mode",
                            detail: "A small helper that stops the lid from putting the Mac to sleep while agents work. Asks for your password once.",
                            state: model.helperInstalled ? .done("Installed") : busyOr("helper", .action("Install…"))) { model.installHelper() }
                    CardDivider()
                    StepRow(symbol: "power", tint: .green, title: "Open at login",
                            detail: "lidrun sits in the menu bar and starts with your Mac.",
                            state: model.loginItem ? .done("On") : busyOr("login", .action("Turn on"))) { model.setLogin(true) }
                }
                if let e = model.error, !model.busy.contains("all") {
                    Text(e).font(.callout).foregroundStyle(.red).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 14)

            HStack {
                Text("You can change all of this later in Settings.")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                if model.setupComplete {
                    Button("Done") { finish() }.keyboardShortcut(.defaultAction).controlSize(.large).prominentGlass()
                } else {
                    Button("Later") { finish() }.controlSize(.large).glassButton()
                    Button(model.busy.contains("all") ? "Setting up…" : "Set up everything") { model.setupEverything() }
                        .keyboardShortcut(.defaultAction).controlSize(.large).prominentGlass()
                        .disabled(!model.busy.isEmpty || !model.inApplications)
                }
            }
            .padding(.horizontal, 20).padding(.bottom, 20).padding(.top, 4)
        }
        .frame(width: 560)
    }

    func agentDetail(_ k: AgentKind, _ s: AgentSetup) -> String {
        switch k {
        case .claude: return "Adds lidrun hooks to ~/.claude/settings.json. Your other settings stay as they are."
        case .codex:
            return s.connected ? "Open Codex once, type /hooks and approve the lidrun hooks."
                : "Adds lidrun hooks to ~/.codex/hooks.json. Codex asks you to approve them once."
        }
    }

    func busyOr(_ key: String, _ s: StepRow.State) -> StepRow.State {
        model.busy.contains(key) || model.busy.contains("all") ? .busy : s
    }

    func finish() {
        UserDefaults.standard.set(true, forKey: "onboarded")
        close()
    }
}

struct StepRow: View {
    enum State: Equatable { case done(String), action(String), unavailable(String), busy }
    let symbol: String
    let tint: Color
    let title: String
    let detail: String
    let state: State
    var action: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            SquareIcon(symbol: symbol, tint: tint, size: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .medium))
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            switch state {
            case .done(let t):
                Label(t, systemImage: "checkmark.circle.fill")
                    .labelStyle(.titleAndIcon).foregroundStyle(.green).font(.system(size: 12, weight: .medium))
            case .action(let t):
                Button(t, action: action).glassButton()
            case .unavailable(let t):
                Text(t).font(.system(size: 12)).foregroundStyle(.secondary)
            case .busy:
                ProgressView().controlSize(.small)
            }
        }
        .padding(.vertical, 8)
    }
}

/// A rounded group like the ones in System Settings.
struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) { content }
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.primary.opacity(0.035)))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
    }
}

struct CardDivider: View {
    var body: some View { Divider().padding(.leading, 40) }
}
