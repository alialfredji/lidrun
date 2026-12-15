import SwiftUI
import AppKit
import LidrunCore

extension Mood {
    var symbol: String {
        switch self {
        case .holding: return "bolt.fill"
        case .idle: return "moon.zzz.fill"
        case .blocked: return "exclamationmark.triangle.fill"
        case .off: return "pause.fill"
        case .disconnected: return "bolt.horizontal.circle"
        }
    }
    var tint: Color {
        switch self {
        case .holding: return .green
        case .idle: return .indigo
        case .blocked: return .orange
        case .off, .disconnected: return .gray
        }
    }
}

/// A coloured circle with a white symbol, like Control Center.
struct Badge: View {
    let symbol: String
    let tint: Color
    var size: CGFloat = 34
    var body: some View {
        ZStack {
            Circle().fill(tint.gradient)
            Image(systemName: symbol)
                .font(.system(size: size * 0.44, weight: .semibold))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
    }
}

/// A System Settings style rounded-square icon.
struct SquareIcon: View {
    let symbol: String
    let tint: Color
    var size: CGFloat = 22
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.25, style: .continuous).fill(tint.gradient)
            Image(systemName: symbol)
                .font(.system(size: size * 0.55, weight: .semibold))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
    }
}

extension RunStatus {
    var tint: Color {
        switch self {
        case .working: return .green
        case .waiting: return .orange
        case .idle: return .blue
        }
    }
}

extension Run {
    var stateText: String {
        switch status {
        case .working: return toolInFlight.map { "running \($0)" } ?? "working"
        case .waiting: return toolInFlight == nil ? "needs your OK" : "asking you something"
        case .idle: return "done, your turn"
        }
    }
    var sinceText: String {
        let m = Int(Date().timeIntervalSince(statusSince) / 60)
        return m < 1 ? "now" : m < 60 ? "\(m)m" : "\(m / 60)h \(m % 60)m"
    }
}

/// Full-width row that highlights on hover, like the items in a macOS 26 menu.
struct HoverRowStyle: ButtonStyle {
    var radius: CGFloat = 8
    var vertical: CGFloat = 5
    func makeBody(configuration: Configuration) -> some View {
        HoverRow(pressed: configuration.isPressed, radius: radius, vertical: vertical) { configuration.label }
    }
}

private struct HoverRow<Label: View>: View {
    let pressed: Bool
    let radius: CGFloat
    let vertical: CGFloat
    @ViewBuilder var label: Label
    @State private var hover = false
    @Environment(\.isEnabled) private var enabled
    var body: some View {
        label
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .padding(.vertical, vertical)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Color.primary.opacity(!enabled ? 0 : pressed ? 0.13 : hover ? 0.07 : 0))
            )
            .opacity(enabled ? 1 : 0.4)
            .onHover { hover = $0 }
    }
}

/// A rounded group, like the modules in Control Center.
struct Module<Content: View>: View {
    var padding: CGFloat = 10
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.primary.opacity(0.05)))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.primary.opacity(0.06)))
    }
}

/// Control Center style toggle: a round icon that fills with colour when on.
struct Tile<Accessory: View>: View {
    let symbol: String
    let title: String
    let detail: String
    let on: Bool
    var action: () -> Void
    @ViewBuilder var accessory: Accessory
    @State private var hover = false

    var body: some View {
        HStack(spacing: 0) {
            Button(action: action) {
                HStack(spacing: 10) {
                    ZStack {
                        Circle().fill(on ? AnyShapeStyle(Color.accentColor.gradient) : AnyShapeStyle(Color.primary.opacity(0.1)))
                        Image(systemName: symbol)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(on ? Color.white : Color.primary.opacity(0.75))
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .frame(width: 32, height: 32)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                        Text(detail).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            accessory.foregroundStyle(.secondary)
        }
        .padding(.vertical, 9).padding(.leading, 9).padding(.trailing, 10)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.primary.opacity(hover ? 0.08 : 0.05)))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.primary.opacity(0.06)))
        .onHover { hover = $0 }
        .animation(.snappy(duration: 0.2), value: on)
    }
}

extension Tile where Accessory == EmptyView {
    init(symbol: String, title: String, detail: String, on: Bool, action: @escaping () -> Void) {
        self.init(symbol: symbol, title: title, detail: detail, on: on, action: action) { EmptyView() }
    }
}

/// "Label    value" line, like the old status list.
struct InfoRow<Value: View>: View {
    let label: String
    @ViewBuilder var value: Value
    var body: some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer(minLength: 8)
            value
        }
        .font(.system(size: 12))
    }
}

/// Small battery level bar with a tick where lidrun lets the Mac sleep.
struct BatteryBar: View {
    let percent: Int
    let floor: Int
    let charging: Bool
    var body: some View {
        let w: CGFloat = 64
        let low = !charging && percent <= floor + 5
        ZStack(alignment: .leading) {
            Capsule().fill(Color.primary.opacity(0.12))
            Capsule().fill(low ? Color.orange : charging ? Color.green : Color.primary.opacity(0.55))
                .frame(width: max(4, w * CGFloat(min(percent, 100)) / 100))
            Capsule().fill(Color.orange)
                .frame(width: 2, height: 11)
                .offset(x: w * CGFloat(floor) / 100 - 0.75)
        }
        .frame(width: w, height: 6)
        .help("The line marks \(floor)%: on battery, lidrun lets the Mac sleep there.")
    }
}

/// Status dot for a session. Working sessions breathe.
struct StatusDot: View {
    let status: RunStatus
    var body: some View {
        Image(systemName: "circle.fill")
            .font(.system(size: 8))
            .foregroundStyle(status.tint)
            .symbolEffect(.pulse, options: .repeating, isActive: status == .working)
            .frame(width: 10)
    }
}

/// A menu item with an icon, as macOS 26 menus show them.
struct MenuRow: View {
    let symbol: String
    let title: String
    var shortcut: String?
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: symbol).font(.system(size: 13)).frame(width: 18).foregroundStyle(.secondary)
                Text(title)
                Spacer()
                if let shortcut { Text(shortcut).foregroundStyle(.tertiary) }
            }
            .font(.system(size: 13))
        }
        .buttonStyle(HoverRowStyle())
    }
}

extension View {
    /// The main button of a view: Liquid Glass on macOS 26, the classic filled style before.
    @ViewBuilder func prominentGlass() -> some View {
        if #available(macOS 26, *) { self.buttonStyle(.glassProminent) } else { self.buttonStyle(.borderedProminent) }
    }

    /// A secondary button: glass on macOS 26, bordered before.
    @ViewBuilder func glassButton() -> some View {
        if #available(macOS 26, *) { self.buttonStyle(.glass) } else { self.buttonStyle(.bordered) }
    }
}
