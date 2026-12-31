import Foundation
import NearbyAircraftCore

/// Types that look alike, in the order of the poster.
public enum AircraftFamily: Sendable, CaseIterable {
    case fourEngineAirliners
    case widebodies
    case narrowbodies
    case propellerAirliners
    case businessJets
    case transports
    case fighters
    case helicopters
    case lightTwins
    case lightAircraft

    init(_ airframe: Airframe) {
        self =
            switch airframe {
            case .fourEngineAirliner: .fourEngineAirliners
            case .widebody: .widebodies
            case .narrowbody: .narrowbodies
            case .propellerAirliner: .propellerAirliners
            case .businessJet: .businessJets
            case .jetTransport, .propellerTransport, .longWing: .transports
            case .fighter: .fighters
            case .helicopter: .helicopters
            case .lightTwin: .lightTwins
            case .lightSingle: .lightAircraft
            }
    }
}

extension CollectionOverview {
    /// A part of the poster that shows all types, whether the user has found them or not.
    public struct PosterSection: Sendable, Identifiable {
        public let family: AircraftFamily
        /// Those that the user has seen are first, then those that have only been on the radar. The most common ones lead.
        public let entries: [Entry]

        public var id: AircraftFamily { family }
        public var seenCount: Int { entries.count { $0.state == .seen } }
    }

    /// Types that the user can expect to see one day. There are many more, but hardly any of them ever fly.
    private static let expectedTypes: [AircraftType] = {
        let inSets = Set(CollectionSet.allCases.flatMap(\.types))
        return Atlas.bundled.aircraftTypes.values.filter { inSets.contains($0.code) || $0.dailyCount >= 25 }
    }()

    static func poster(with cards: [ShortCode: AircraftCard]) -> [PosterSection] {
        let expected = Set(expectedTypes.map(\.code))
        let others = cards.keys.filter { !expected.contains($0) }.compactMap(Atlas.bundled.aircraftType)
        let entries = (expectedTypes + others).map { Entry(type: $0, card: cards[$0.code]) }
        let families = Dictionary(grouping: entries) { AircraftFamily($0.type.airframe) }
        return AircraftFamily.allCases.compactMap { family in
            families[family].map { entries in
                PosterSection(
                    family: family,
                    entries: entries.sorted { first, second in
                        (second.state.rank, second.type.dailyCount, first.type.code)
                            < (first.state.rank, first.type.dailyCount, second.type.code)
                    }
                )
            }
        }
    }

    /// Returns the part of the poster that belongs to a set, or all of it.
    public func poster(of set: CollectionSet?) -> [PosterSection] {
        guard let set else { return poster }
        let types = Set(set.types)
        return poster.compactMap { section in
            let entries = section.entries.filter { types.contains($0.id) }
            return entries.isEmpty ? nil : PosterSection(family: section.family, entries: entries)
        }
    }
}

extension CardFace.State {
    fileprivate var rank: Int {
        switch self {
        case .missing: 0
        case .onRadar: 1
        case .seen: 2
        }
    }
}

/// A type on the poster: its aircraft in the ink of its card, and its code.
public struct PosterFigure: Sendable, Equatable {
    public static let size = CGSize(width: 78, height: 92)

    public let drawing: LineDrawing

    public init(of entry: CollectionOverview.Entry) { self.init(of: entry.type, entry.scarcity, entry.state) }

    /// A type that somebody has seen.
    public init(of type: AircraftType) { self.init(of: type, type.scarcity, .seen) }

    private init(of type: AircraftType, _ scarcity: AircraftType.Scarcity, _ state: CardFace.State) {
        var drawing = LineDrawing()
        // The largest wings have 211 feet. To scale, a light aircraft next to them would only be a dot.
        let size = 72 * pow(min(1, type.airframe.wingspan / 211), 0.45)
        let silhouette = Silhouette(of: type).elements(around: CGPoint(x: 39, y: 39), size: size)
        let ink = CardInk(scarcity)
        if state == .seen {
            drawing.engrave(silhouette, spacing: 1.5, lineWidth: 0.8, color: ink.color)
        } else {
            CardFace.add(silhouette, state, lineWidth: 0.8, ink.outline, to: &drawing)
        }
        drawing.write(
            type.code.string,
            at: CGPoint(x: 39, y: 81),
            in: StrokeFont(height: 7.5, lineWidth: 1),
            state == .seen ? .ink : .dimmedInk,
            opacity: state == .missing ? 0.6 : 1,
            alignment: .center,
            maximumWidth: Self.size.width - 8
        )
        self.drawing = drawing
    }
}
