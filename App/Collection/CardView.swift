import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI
import UIKit

/// A photo of the user on a card.
struct CardPhoto {
    let image: UIImage
    let caption: PhotoAlbum.Caption
}

/// Draws a card as large as the place that it gets.
struct CardView: View {
    private let face: CardFace
    private let label: String
    private var photo: UIImage?
    /// Whether the postmark is already on the card.
    private var isStamped = true

    /// A card with everything about a type.
    ///
    /// - Parameters:
    ///   - photo: Takes the place of the silhouette.
    ///   - isShared: Whether others will see it. From the time and the distance, they could calculate where the user was.
    ///   - isStamped: When this becomes `true`, the postmark comes down on the card.
    init(
        _ entry: CollectionOverview.Entry,
        photo: CardPhoto? = nil,
        units: UnitSystem,
        isShared: Bool = false,
        isStamped: Bool = true
    ) {
        let texts = CardFace.Texts(entry, photo?.caption, units: units, isShared: isShared)
        face = CardFace(of: entry.type, entry.state, texts, scarcity: entry.scarcity, hasPhoto: photo != nil)
        label = entry.accessibilityLabel
        self.photo = photo?.image
        self.isStamped = isStamped
    }

    init(thumbnailOf entry: CollectionOverview.Entry) {
        face = CardFace(thumbnailOf: entry.type, entry.state, scarcity: entry.scarcity)
        label = entry.accessibilityLabel
    }

    init(thumbnailOf type: AircraftType, isSeen: Bool) {
        face = CardFace(thumbnailOf: type, isSeen ? .seen : .onRadar)
        label = type.name
    }

    init(_ target: DailyTarget, units: UnitSystem) {
        face = CardFace(of: target, label: target.shortName(units))
        label = target.name(units)
    }

    var body: some View {
        let place = photo.flatMap { face.placement(ofPhoto: $0.size) }
        Canvas { @Sendable [face, photo = photo.map(Image.init(uiImage:))] context, size in
            context.scaleBy(x: size.width / face.size.width, y: size.height / face.size.height)
            context.draw(face.drawing)
            if let photo, let place, let frame = face.photoFrame {
                context.clip(to: Path(frame))
                context.draw(photo, in: place)
            }
        }
        .overlay {
            LineDrawingCanvas(drawing: face.stamp, size: face.size)
                .scaleEffect(isStamped ? 1 : 2.4, anchor: UnitPoint(CardFace.stampPosition))
                .opacity(isStamped ? 1 : 0)
        }
        .aspectRatio(face.size, contentMode: .fit)
        .accessibilityElement()
        .accessibilityLabel(label)
    }
}

extension CardView {
    /// What changes while the user tilts the card: the colors of the ink, and the light that runs over the paper.
    ///
    /// - Parameter tilt: From -1 to 1.
    func light(tilt: Double) -> some View {
        let colors = face.ink.colors(tilt: tilt).map { Color(red: $0.x, green: $0.y, blue: $0.z) }
        let isEngraved = photo == nil && !face.engraving.shapes.isEmpty
        return ZStack {
            if isEngraved {
                RadialGradient(
                    colors: [colors[colors.count / 2].opacity(0.24), .clear],
                    center: UnitPoint(x: 0.5 - 0.1 * tilt, y: 0.4),
                    startRadius: 0,
                    endRadius: 190
                )
                .blendMode(.plusLighter)
                LinearGradient(
                    colors: colors,
                    startPoint: UnitPoint(x: 0.24, y: 0.22),
                    endPoint: UnitPoint(x: 0.76, y: 0.58)
                )
                .mask { LineDrawingCanvas(drawing: face.engraving, size: face.size) }
            }
            LinearGradient(
                stops: [
                    Gradient.Stop(color: .clear, location: 0.36),
                    Gradient.Stop(color: .white.opacity(0.09), location: 0.5),
                    Gradient.Stop(color: .clear, location: 0.64),
                ],
                startPoint: UnitPoint(x: -0.4 + tilt, y: 0),
                endPoint: UnitPoint(x: 1.4 + tilt, y: 1)
            )
            .blendMode(.plusLighter)
        }
        .aspectRatio(face.size, contentMode: .fit)
        .clipShape(.rect(cornerRadius: 12))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// The card as a picture that the user can share.
    var picture: UIImage { face.picture(with: photo) }
}

extension CollectionOverview.Entry {
    fileprivate var accessibilityLabel: String { "\(type.name), \(String(localized: state.name))" }
}

extension CardFace.Texts {
    fileprivate init(
        _ entry: CollectionOverview.Entry,
        _ photo: PhotoAlbum.Caption?,
        units: UnitSystem,
        isShared: Bool
    ) {
        var contactLines = [String(localized: entry.state.name)]
        var postmark: [String] = []
        if let contact = entry.contact {
            let name = contact.registration.isEmpty ? contact.name : contact.registration.string
            let distance = isShared ? nil : units.text(distance: contact.distance)
            contactLines += [
                contact.date.formatted(date: .abbreviated, time: isShared ? .omitted : .shortened),
                [name, distance, units.text(altitude: contact.altitude)].compactMap(\.self).joined(separator: "  "),
            ]
            postmark = [
                contact.date.formatted(.dateTime.month(.abbreviated).day()), String(localized: "Seen"),
                contact.date.formatted(.dateTime.year()),
            ]
        }
        self.init(
            scarcity: String(localized: entry.scarcity.name),
            dailyCount: (entry.type.dailyCountText, String(localized: "Per day worldwide")),
            engines: String(inflecting: "^[\(entry.type.engineCount) engine](inflect: true)"),
            contact: contactLines,
            postmark: postmark,
            photo: photo.map { "\($0.aircraft)  \($0.date.formatted(date: .abbreviated, time: .omitted))" } ?? ""
        )
    }
}

extension AircraftType {
    /// The decimal tells how rare the rarest types are.
    fileprivate var dailyCountText: String {
        dailyCount.formatted(.number.precision(.fractionLength(dailyCount < 10 ? 0...1 : 0...0)))
    }
}
