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
        case .idle: return Color.secondary.opacity(0.45)
        }
    }
}

extension Run {
    var stateText: String {
        switch status {
        case .working: return toolInFlight.map { "running \($0)" } ?? "working"
        case .waiting: return "waiting for you"
        case .idle: return "idle"
        }
    }
    var sinceText: String {
        let m = Int(Date().timeIntervalSince(statusSince) / 60)
        return m < 1 ? "now" : m < 60 ? "\(m)m" : "\(m / 60)h \(m % 60)m"
    }
}

/// Full-width row that highlights on hover, like the items in a macOS menu bar panel.
struct HoverRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        HoverRow(pressed: configuration.isPressed) { configuration.label }
    }
}

private struct HoverRow<Label: View>: View {
    let pressed: Bool
    @ViewBuilder var label: Label
    @State private var hover = false
    var body: some View {
        label
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.primary.opacity(pressed ? 0.14 : hover ? 0.08 : 0))
            )
            .onHover { hover = $0 }
    }
}

/// Control Center style toggle tile.
struct Tile: View {
    let symbol: String
    let title: String
    let detail: String
    let on: Bool
    var action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Badge(symbol: symbol, tint: on ? .accentColor : Color.primary.opacity(0.18), size: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 12, weight: .semibold))
                    Text(detail).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(9)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.primary.opacity(hover ? 0.09 : 0.055))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}
