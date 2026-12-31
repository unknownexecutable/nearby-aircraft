import Foundation
import NearbyAircraftCore

/// A card with the silhouette of an aircraft type, like the ones from which spotters learned to recognize aircraft.
public struct CardFace: Sendable, Equatable {
    public enum State: Sendable, CaseIterable {
        /// No aircraft of the type has been in the area around the user yet.
        case missing
        case onRadar
        /// The user has seen one.
        case seen
    }

    /// The words on a card, in the language of the user. The letters are Latin.
    public struct Texts: Sendable {
        /// How rare the type is.
        let scarcity: String
        /// The number of aircraft on an average day, and what it means.
        let dailyCount: (number: String, caption: String)
        /// Such as `2 engines`.
        let engines: String
        /// Of the first contact or the first sighting. The first line is a title.
        let contact: [String]
        /// The lines of the postmark on the card of a type that the user has seen: the day, a word and the year.
        let postmark: [String]
        /// Which aircraft is on the photo, and when it was taken.
        let photo: String

        public init(
            scarcity: String,
            dailyCount: (number: String, caption: String),
            engines: String,
            contact: [String],
            postmark: [String] = [],
            photo: String = ""
        ) {
            self.scarcity = scarcity
            self.dailyCount = dailyCount
            self.engines = engines
            self.contact = contact
            self.postmark = postmark
            self.photo = photo
        }
    }

    public let size: CGSize
    public let drawing: LineDrawing
    /// The aircraft alone, for a view that shows it in the moving colors of the ``ink``. It is empty unless the user has seen one.
    public let engraving: LineDrawing
    public let ink: CardInk
    /// The postmark on the card of a type that the user has seen.
    public let stamp: LineDrawing
    /// Where the photo of the user is, or `nil` if the card shows the silhouette.
    public let photoFrame: CGRect?

    private static let stampCenter = CGPoint(x: 268, y: 397)
    /// As parts of the width and the height.
    public static let stampPosition = SIMD2(stampCenter.x / 320, stampCenter.y / 448)

    private static let codeFont = StrokeFont(height: 17, widthScale: 0.92, lineWidth: 1.7)
    private static let numberFont = StrokeFont(height: 17, lineWidth: 1.5)
    private static let nameFont = StrokeFont(height: 12, widthScale: 0.92, lineWidth: 1.35)
    private static let textFont = StrokeFont(height: 8.4, lineWidth: 1.1)
    private static let titleFont = StrokeFont(height: 11, widthScale: 1, lineWidth: 1.5)
    private static let captionFont = StrokeFont(height: 6.4, lineWidth: 0.9)

    /// A card with everything about the type, to look at and to share.
    ///
    /// - Parameters:
    ///   - scarcity: `nil` for that of the type today.
    ///   - hasPhoto: Whether there is a photo of the user in the place of the silhouette.
    public init(
        of type: AircraftType,
        _ state: State,
        _ texts: Texts,
        scarcity: AircraftType.Scarcity? = nil,
        hasPhoto: Bool = false
    ) {
        let scarcity = scarcity ?? type.scarcity
        ink = CardInk(scarcity)
        size = CGSize(width: 320, height: 448)
        var engraving = LineDrawing()
        var drawing = LineDrawing()
        Self.addFrame(to: &drawing, in: CGRect(origin: .zero, size: size), cornerRadius: 12)
        let (left, right) = (22.0, size.width - 22)
        if hasPhoto {
            let frame = CGRect(x: left, y: 64, width: right - left, height: 226)
            photoFrame = frame
            drawing.add(.rectangle(frame), .line(width: 0.9), .phosphor, opacity: 0.45)
            let caption = StrokeFont.supported(texts.photo) ?? ""
            drawing.write(caption, at: CGPoint(x: left, y: 298), in: Self.captionFont, .dimmedInk)
        } else {
            photoFrame = nil
            let center = CGPoint(x: size.width / 2, y: 180)
            Self.addRings(around: center, radius: 112, to: &drawing)
            let silhouette = Silhouette(of: type).elements(around: center, size: 168)
            if state == .seen {
                drawing.engrave(silhouette, color: ink.color)
                engraving.engrave(silhouette) { _ in .ink }
            } else {
                Self.add(silhouette, state, lineWidth: 1.4, ink.outline, to: &drawing)
            }
        }
        drawing.write(type.code.string, at: CGPoint(x: left, y: 22), in: Self.codeFont, .ink)
        drawing.write(
            texts.dailyCount.number,
            at: CGPoint(x: right, y: 22),
            in: Self.numberFont,
            .ink,
            alignment: .trailing
        )
        drawing.write(
            texts.dailyCount.caption,
            at: CGPoint(x: right, y: 45),
            in: Self.textFont,
            .dimmedInk,
            alignment: .trailing
        )
        drawing.write(
            StrokeFont.supported(type.name) ?? "",
            at: CGPoint(x: left, y: 318),
            in: Self.nameFont,
            .ink,
            maximumWidth: right - left
        )
        drawing.write(texts.scarcity, at: CGPoint(x: left, y: 338), in: Self.textFont, .dimmedInk)
        drawing.write(texts.engines, at: CGPoint(x: right, y: 338), in: Self.textFont, .dimmedInk, alignment: .trailing)
        Self.add(texts.contact, state, in: CGRect(x: left, y: 362, width: right - left, height: 62), to: &drawing)
        var stamp = LineDrawing()
        if state == .seen {
            let color = LineDrawing.Color.evening(scarcity >= .rare ? 0.88 : 0.06)
            Self.addPostmark(texts.postmark, around: Self.stampCenter, color, to: &stamp)
        }
        self.drawing = drawing
        self.engraving = engraving
        self.stamp = stamp
    }

    /// Returns where a photo of this size fills its frame, or `nil` if there is none. What is outside of the frame is not visible.
    public func placement(ofPhoto size: CGSize) -> CGRect? {
        guard let frame = photoFrame, size.width > 0, size.height > 0 else { return nil }
        let scale = max(frame.width / size.width, frame.height / size.height)
        let (width, height) = (size.width * scale, size.height * scale)
        return CGRect(x: frame.midX - width / 2, y: frame.midY - height / 2, width: width, height: height)
    }

    /// A small card for a page with many of them.
    public init(thumbnailOf type: AircraftType, _ state: State, scarcity: AircraftType.Scarcity? = nil) {
        let scarcity = scarcity ?? type.scarcity
        let label = type.code.string
        self.init(thumbnailWithLabel: label, isDimmed: state == .missing, scarcity) { center, drawing in
            let silhouette = Silhouette(of: type).elements(around: center, size: 66)
            if state == .seen {
                drawing.engrave(silhouette, spacing: 1.6, lineWidth: 0.9, color: CardInk(scarcity).color)
            } else {
                Self.add(silhouette, state, lineWidth: 1, CardInk(scarcity).outline, to: &drawing)
            }
        }
    }

    init(
        thumbnailWithLabel label: String,
        isDimmed: Bool = false,
        _ scarcity: AircraftType.Scarcity = .common,
        _ addSymbol: (_ center: CGPoint, _ drawing: inout LineDrawing) -> Void
    ) {
        size = CGSize(width: 108, height: 132)
        photoFrame = nil
        (engraving, stamp) = (LineDrawing(), LineDrawing())
        ink = CardInk(scarcity)
        var drawing = LineDrawing()
        Self.addFrame(to: &drawing, in: CGRect(origin: .zero, size: size), cornerRadius: 8)
        let center = CGPoint(x: size.width / 2, y: 54)
        Self.addRings(around: center, radius: 42, to: &drawing)
        addSymbol(center, &drawing)
        drawing.write(
            StrokeFont.supported(label) ?? "",
            at: CGPoint(x: center.x, y: 108),
            in: StrokeFont(height: 10, lineWidth: 1.2),
            isDimmed ? .dimmedInk : .ink,
            opacity: isDimmed ? 0.6 : 1,
            alignment: .center,
            maximumWidth: size.width - 16
        )
        self.drawing = drawing
    }

    private static func addFrame(to drawing: inout LineDrawing, in frame: CGRect, cornerRadius: Double) {
        let outline = [LineDrawing.Element].roundedRectangle(frame.insetBy(dx: 0.5, dy: 0.5), radius: cornerRadius)
        drawing.add(outline, .area, .background)
        drawing.add(outline, .line(width: 0.9), .phosphor, opacity: 0.45)
    }

    /// The rings of a scope, on which the aircraft is the only echo.
    private static func addRings(around center: CGPoint, radius: Double, to drawing: inout LineDrawing) {
        let rings = [1.0 / 3, 2.0 / 3, 1].flatMap { [LineDrawing.Element].circle(around: center, radius: $0 * radius) }
        drawing.add(rings, .line(width: 0.6), .phosphor, opacity: 0.22)
        let marks = stride(from: 0.0, to: 360, by: 10).flatMap { direction in
            let angle = direction * .pi / 180
            let end = radius * (direction.truncatingRemainder(dividingBy: 30) == 0 ? 0.92 : 0.96)
            return [LineDrawing.Element].line(
                from: CGPoint(x: center.x + radius * sin(angle), y: center.y - radius * cos(angle)),
                to: CGPoint(x: center.x + end * sin(angle), y: center.y - end * cos(angle))
            )
        }
        drawing.add(marks, .line(width: 0.7, isRounded: false), .phosphor, opacity: 0.4)
    }

    /// An aircraft that the user has seen is filled. The others are only an outline.
    static func add(
        _ silhouette: [LineDrawing.Element],
        _ state: State,
        lineWidth: Double,
        _ color: LineDrawing.Color = .ink,
        to drawing: inout LineDrawing
    ) {
        if state != .seen {
            // Only the outer half of the line remains, so that nothing is visible where parts overlap.
            drawing.add(silhouette, .line(width: 2 * lineWidth), color, opacity: state == .onRadar ? 0.95 : 0.45)
        }
        drawing.add(silhouette, .silhouette, state == .seen ? color : .background)
    }

    private static func add(_ lines: [String], _ state: State, in frame: CGRect, to drawing: inout LineDrawing) {
        guard let title = lines.first else { return }
        drawing.add(
            .line(from: CGPoint(x: frame.minX, y: frame.minY), to: CGPoint(x: frame.maxX, y: frame.minY)),
            .line(width: 0.6),
            .phosphor,
            opacity: 0.35
        )
        let color: LineDrawing.Color = state == .seen ? .ink : .dimmedInk
        drawing.write(title, at: CGPoint(x: frame.minX, y: frame.minY + 13), in: titleFont, color)
        for (index, line) in lines.dropFirst().enumerated() {
            let position = CGPoint(x: frame.minX, y: frame.minY + 34 + Double(index) * 14)
            drawing.write(line, at: position, in: textFont, color, maximumWidth: frame.width)
        }
    }

    private static func addPostmark(
        _ lines: [String],
        around center: CGPoint,
        _ color: LineDrawing.Color,
        to drawing: inout LineDrawing
    ) {
        guard lines.count == 3 else { return }
        var postmark = LineDrawing()
        for (radius, width) in [(29.0, 1.1), (25.5, 0.6)] {
            postmark.add(.circle(around: .zero, radius: radius), .line(width: width), color, opacity: 0.85)
        }
        let small = StrokeFont(height: 6, lineWidth: 0.9)
        postmark.write(lines[0], at: CGPoint(x: 0, y: -16), in: small, color, opacity: 0.9, alignment: .center)
        postmark.write(
            lines[1],
            at: CGPoint(x: 0, y: -5),
            in: StrokeFont(height: 10, lineWidth: 1.4),
            color,
            alignment: .center,
            maximumWidth: 44
        )
        postmark.write(lines[2], at: CGPoint(x: 0, y: 10), in: small, color, opacity: 0.9, alignment: .center)
        drawing.add(postmark, rotatedBy: -13, around: center)
    }
}
