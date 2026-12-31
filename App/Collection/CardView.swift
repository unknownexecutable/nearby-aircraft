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

    /// A card with everything about a type.
    ///
    /// - Parameters:
    ///   - photo: Takes the place of the silhouette.
    ///   - isShared: Whether others will see it. From the time and the distance, they could calculate where the user was.
    init(
        _ entry: CollectionOverview.Entry,
        photo: CardPhoto? = nil,
        units: UnitSystem,
        isShared: Bool = false
    ) {
        let texts = CardFace.Texts(entry, photo?.caption, units: units, isShared: isShared)
        face = CardFace(of: entry.type, entry.state, texts, hasPhoto: photo != nil)
        label = entry.accessibilityLabel
        self.photo = photo?.image
    }

    init(thumbnailOf entry: CollectionOverview.Entry) {
        face = CardFace(thumbnailOf: entry.type, entry.state)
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
        .aspectRatio(face.size, contentMode: .fit)
        .accessibilityElement()
        .accessibilityLabel(label)
    }
}

extension CardView {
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
