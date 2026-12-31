import Foundation

/// Something that is worth looking for today.
public struct DailyTarget: Sendable, Hashable, Codable, Identifiable {
    public enum Goal: Sendable, Hashable {
        case type(ShortCode)
        /// The ICAO code of the airline.
        case airline(ShortCode)
        case feature(Feature)
        /// A rare type of which the user has not seen any aircraft yet.
        case newRareType
    }

    /// What aircraft of several types have in common.
    public enum Feature: String, Sendable, CaseIterable {
        case airliner
        case widebody
        case fourEngines
        case turboprop
        case businessJet
        case helicopter
        case military
        /// Above ``minimumHighAltitude``.
        case highAltitude
    }

    public enum Difficulty: Int, Sendable, Codable, CaseIterable {
        case easy
        case medium
        case hard

        public var points: Int {
            switch self {
            case .easy: 5
            case .medium: 10
            case .hard: 20
            }
        }
    }

    public let goal: Goal
    public let difficulty: Difficulty
    /// The names of all aircraft that the user has seen today and that fit.
    var solutions: [String]
    /// Whether the user has got the points for it here. Another device can have reached one of the same difficulty before.
    var hasBroughtPoints = false
    /// The name of the aircraft with which the user has reached the goal, or `nil`.
    public var solution: String? { solutions.first }

    public var id: Goal { goal }

    package init(goal: Goal, difficulty: Difficulty, solutions: [String] = []) {
        self.goal = goal
        self.difficulty = difficulty
        self.solutions = solutions
    }
}

extension DailyTarget.Goal {
    /// Returns all goals that an aircraft reaches, except for ``newRareType``.
    static func goals(for track: Track, at altitude: Altitude) -> Set<DailyTarget.Goal> {
        let type = Atlas.bundled.aircraftType(track.type)
        var goals: Set<DailyTarget.Goal> = []
        if let type { goals.insert(.type(type.code)) }
        if let airline = track.airline { goals.insert(.airline(airline)) }
        for feature in DailyTarget.Feature.allCases where feature.applies(to: track, type, at: altitude) {
            goals.insert(.feature(feature))
        }
        return goals
    }

    /// Whether the user reaches the goal when they see an aircraft.
    ///
    /// - Parameter seenTypes: The types that the user has seen before.
    package func isReached(by track: Track, at altitude: Altitude, seenTypes: Set<ShortCode>) -> Bool {
        guard self == .newRareType else { return Self.goals(for: track, at: altitude).contains(self) }
        return Atlas.bundled.aircraftType(track.type).map { $0.scarcity >= .rare && !seenTypes.contains($0.code) }
            ?? false
    }
}

extension DailyTarget.Feature {
    public static let minimumHighAltitude: Feet = 38_000

    fileprivate func applies(to track: Track, _ type: AircraftType?, at altitude: Altitude) -> Bool {
        switch self {
        case .airliner: track.airline != nil && type?.airframe.isAirliner == true
        case .widebody: type.map { [.widebody, .fourEngineAirliner].contains($0.airframe) } ?? false
        case .fourEngines: type?.engineCount == 4
        case .turboprop: type?.airframe == .propellerAirliner
        case .businessJet: type?.airframe == .businessJet
        case .helicopter: type?.airframe == .helicopter
        case .military: track.isMilitary
        case .highAltitude: altitude.feet ?? 0 > Self.minimumHighAltitude
        }
    }
}

/// Goals are stored in the form `type:B744`.
extension DailyTarget.Goal: Codable {
    var key: String {
        switch self {
        case .type(let code): "type:\(code)"
        case .airline(let code): "airline:\(code)"
        case .feature(let feature): "feature:\(feature.rawValue)"
        case .newRareType: "newRareType"
        }
    }

    init?(key: String) {
        let parts = key.split(separator: ":", maxSplits: 1).map(String.init)
        switch (parts.first, parts.last) {
        case ("type", let code?): self = .type(ShortCode(code))
        case ("airline", let code?): self = .airline(ShortCode(code))
        case ("feature", let name?):
            guard let feature = DailyTarget.Feature(rawValue: name) else { return nil }
            self = .feature(feature)
        case ("newRareType", _): self = .newRareType
        default: return nil
        }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let goal = Self(key: try container.decode(String.self)) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "The goal is not supported.")
        }
        self = goal
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(key)
    }
}
