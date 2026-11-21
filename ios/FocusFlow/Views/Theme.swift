import SwiftUI

extension Color {
    static let ffIndigo = Color(red: 0.310, green: 0.275, blue: 0.898)
    static let ffTeal = Color(red: 0.059, green: 0.616, blue: 0.541)
    static let ffOrange = Color(red: 0.878, green: 0.478, blue: 0.043)
    static let ffAmber = Color(red: 0.718, green: 0.475, blue: 0.122)
    static let ffRed = Color(red: 0.863, green: 0.149, blue: 0.149)
    static let ffBackground = Color(.systemGroupedBackground)
    static let ffCard = Color(.secondarySystemGroupedBackground)
}

struct Card<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: Content
    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(padding)
            .background(Color.ffCard, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color(.separator).opacity(0.35)))
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .foregroundStyle(.white)
            .background(Color.ffIndigo.opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.4),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

struct GhostButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .foregroundStyle(.primary)
            .background(Color.ffCard.opacity(configuration.isPressed ? 0.7 : 1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color(.separator).opacity(0.5)))
    }
}

struct Chip: View {
    let label: String
    let selected: Bool
    var compact = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(label)
                .font(compact ? .subheadline : .body.weight(.semibold))
                .lineLimit(1)
                .padding(.vertical, compact ? 8 : 10)
                .padding(.horizontal, compact ? 12 : 4)
                .frame(maxWidth: compact ? nil : .infinity)
                .foregroundStyle(selected ? Color.white : Color.primary)
                .background(selected ? Color.ffIndigo : Color.ffCard, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(selected ? Color.ffIndigo : Color(.separator).opacity(0.5)))
        }
        .buttonStyle(.plain)
    }
}

struct Eyebrow: View {
    let text: String
    var color: Color = .secondary
    var body: some View {
        Text(text.uppercased()).font(.caption.weight(.bold)).tracking(0.6).foregroundStyle(color)
    }
}

/// Icon in a tinted circle, used on prompts.
struct PromptIcon: View {
    let systemName: String
    let tint: Color
    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 26, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: 62, height: 62)
            .background(tint.opacity(0.14), in: Circle())
    }
}

func mmss(_ seconds: Int) -> String { String(format: "%02d:%02d", seconds / 60, seconds % 60) }

/// Flow layout for wrapping chips.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x + s.width > width, x > 0 { x = 0; y += rowH + spacing; rowH = 0 }
            x += s.width + spacing; rowH = max(rowH, s.height)
        }
        return CGSize(width: width == .infinity ? x : width, height: y + rowH)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x + s.width > bounds.maxX, x > bounds.minX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing; rowH = max(rowH, s.height)
        }
    }
}
