import AppIntents
import SwiftUI

/// The word REFRESH and the ring, on the Home Screen.
struct RefreshIntent: AppIntent {
    static let title: LocalizedStringResource = "Refresh the radar"
    static let isDiscoverable = false
    @Parameter(title: "Search radius") var radius: String
    @Parameter(title: "Ground traffic") var ground: Bool

    init() {}
    init(_ choice: Choice) {
        radius = choice.radius
        ground = choice.ground
    }

    func perform() async throws -> some IntentResult {
        _ = await Engine.shared.refresh(Choice(radius: radius, ground: ground), isTap: true)
        return .result()
    }
}

/// Draws a node and all that it holds. In the app a tap calls `tap`, on the Home Screen it runs the intent.
struct PieceView: View {
    let piece: Piece
    let choice: Choice
    var tap: (() -> Void)?

    var body: some View {
        core
            .frame(width: piece.number("width"), height: piece.number("height"), alignment: piece.type == "ZStack" ? .topLeading : piece.word("frameAlign") == "leading" ? .leading : .center)
            .modifier(Cut(kind: piece.word("clip"), corner: piece.number("cornerRadius")))
            .scaleEffect(piece.number("scale") ?? 1)
            .rotationEffect(.degrees(Double(piece.number("rotation") ?? 0)))
            .offset(piece.offset)
            .opacity(Double(piece.number("opacity") ?? 1))
            .animation(piece.glide == nil ? nil : .linear(duration: 2), value: piece.glide)
    }

    private var kids: some View {
        ForEach(piece.children) { PieceView(piece: $0, choice: choice, tap: tap) }
    }

    @ViewBuilder private var core: some View {
        switch piece.type {
        case "ZStack": ZStack(alignment: .topLeading) { kids }
        case "VStack": VStack(alignment: piece.word("align") == "leading" ? .leading : .center, spacing: piece.number("spacing")) { kids }
        case "HStack": HStack(spacing: piece.number("spacing")) { kids }
        case "Canvas": Canvas { context, _ in piece.drawing?.draw(in: context) }.accessibilityHidden(true)
        case "Progress": progress
        case "Text": words
        case "Path": Outline(steps: piece.steps).fill(.primary)
        case "Link": if let url = piece.url { Link(destination: url) { ZStack { kids } }.accessibilityLabel(Text(piece.word("label") ?? "Open")) }
        case "Button": button.accessibilityLabel(Text(piece.word("label") ?? "Refresh"))
        case "Capsule": Color.clear.contentShape(Capsule())
        default: Color.clear.contentShape(Rectangle())
        }
    }

    @ViewBuilder private var button: some View {
        if let tap {
            Button(action: tap) { ZStack { kids } }.buttonStyle(Glow())
        } else {
            Button(intent: RefreshIntent(choice)) { ZStack { kids } }.buttonStyle(Glow())
        }
    }

    @ViewBuilder private var progress: some View {
        if let range = piece.range {
            if piece.word("style") == "circular" {
                // Only widgets draw this style as a ring, so the app draws its own.
                if tap == nil {
                    ProgressView(timerInterval: range, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }.progressViewStyle(.circular).tint(piece.color)
                } else {
                    Ring(range: range, color: piece.color ?? .white)
                }
            } else {
                ProgressView(timerInterval: range, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }.progressViewStyle(.linear).tint(piece.color)
            }
        }
    }

    private var words: some View {
        let text: Text
        if let range = piece.range { text = Text(timerInterval: range, countsDown: true) } else if let date = piece.date { text = Text(date, style: .timer) } else { text = Text(verbatim: piece.text ?? "") }
        let weights: [String: Font.Weight] = ["regular": .regular, "medium": .medium, "semibold": .semibold, "bold": .bold]
        return text
            .font(.system(size: piece.number("font") ?? 13, weight: weights[piece.word("weight") ?? ""] ?? .regular).monospacedDigit())
            .fontWidth(piece.word("fontWidth") == "condensed" ? .condensed : .standard)
            .tracking(piece.number("tracking") ?? 0)
            .foregroundStyle(piece.color ?? .primary)
            .lineLimit(1)
            .minimumScaleFactor(piece.number("minScale") ?? 1)
            .multilineTextAlignment(piece.word("textAlign") == "center" ? .center : .leading)
    }
}

/// How a tapped control looks: a soft light in its own shape.
struct Glow: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.overlay(Color.white.opacity(configuration.isPressed ? 0.14 : 0))
    }
}

struct Cut: ViewModifier {
    let kind: String?
    let corner: CGFloat?

    @ViewBuilder func body(content: Content) -> some View {
        if kind == "circle" { content.clipShape(Circle()) } else if kind == "capsule" { content.clipShape(Capsule()) } else if let corner { content.clipShape(RoundedRectangle(cornerRadius: corner)) } else { content }
    }
}

struct Ring: View {
    let range: ClosedRange<Date>
    let color: Color

    var body: some View {
        TimelineView(.periodic(from: range.lowerBound, by: 0.5)) { time in
            GeometryReader { room in
                let side = room.size.width, line = side * 0.09, part = time.date.timeIntervalSince(range.lowerBound) / range.upperBound.timeIntervalSince(range.lowerBound)
                ZStack {
                    Circle().stroke(color.opacity(0.25), lineWidth: line)
                    Circle().trim(from: 0, to: min(1, max(0, part))).stroke(color, style: StrokeStyle(lineWidth: line, lineCap: .round)).rotationEffect(.degrees(-90)).animation(.linear(duration: 0.5), value: part)
                }
                .padding(side * 0.0476)
            }
        }
    }
}

/// A Path node: its steps count from 0 to 1 in its frame.
struct Outline: Shape {
    let steps: [(String, [CGFloat])]

    func path(in rect: CGRect) -> Path {
        var p = Path()
        for (op, n) in steps {
            func at(_ i: Int) -> CGPoint { CGPoint(x: rect.minX + n[i] * rect.width, y: rect.minY + n[i + 1] * rect.height) }
            switch op {
            case "M" where n.count >= 2: p.move(to: at(0))
            case "L" where n.count >= 2: p.addLine(to: at(0))
            case "Q" where n.count >= 4: p.addQuadCurve(to: at(2), control: at(0))
            case "C" where n.count >= 6: p.addCurve(to: at(4), control1: at(0), control2: at(2))
            case "Z": p.closeSubpath()
            default: break
            }
        }
        return p
    }
}
