import Foundation
import NearbyAircraftCore

/// The friends around the user, by direction and distance. North is up.
///
/// Some of them live in the same town and others on the other side of the world, so the distances have a logarithmic scale.
public struct FriendsDial: Sendable {
    public struct Place: Sendable, Identifiable {
        public let friend: FriendProfile
        /// Clockwise from north.
        public let direction: Degrees
        public let distance: NauticalMiles
        public fileprivate(set) var position: CGPoint

        public var id: FriendProfile.ID { friend.id }
    }

    /// Of the whole dial. The antenna of the user is in its middle.
    public static let size = CGSize(width: 360, height: 360)
    /// Of the circle for a friend.
    public static let placeDiameter = 42.0
    private static let center = CGPoint(x: size.width / 2, y: size.height / 2)
    /// In the middle, there is an aircraft.
    private static let innerRadius = 62.0
    private static let outerRadius = 140.0
    private static let edgeRadius = 168.0
    /// The name of a friend is below their circle.
    private static let minimumSpacing = CGSize(width: 48, height: 58)
    /// With more friends, there would be no space left.
    private static let maximumCount = 10

    /// The closest friend is first.
    public let places: [Place]
    public let drawing: LineDrawing

    /// - Parameter location: `nil` if it is not known where the user is.
    init(of friends: [FriendProfile], around location: Coordinate?, units: UnitSystem) {
        places = Self.separated(Self.closestPlaces(of: friends, to: location))
        drawing = Self.drawing(isEmpty: places.isEmpty, units: units)
    }

    /// Returns the friends for whom there is space.
    static func closestPlaces(of friends: [FriendProfile], to location: Coordinate?) -> [Place] {
        let places = friends.compactMap { friend -> Place? in
            guard let location, let place = friend.place else { return nil }
            let (direction, distance) = (location.bearing(to: place), location.distance(to: place))
            let position = Self.point(toward: direction, radius: Self.radius(of: distance))
            return Place(friend: friend, direction: direction, distance: distance, position: position)
        }
        return Array(places.sorted { ($0.distance, $0.id) < ($1.distance, $1.id) }.prefix(maximumCount))
    }

    /// Begins at 25 miles and ends on the other side of the world.
    private static func radius(of distance: NauticalMiles) -> Double {
        let part = log(max(1, distance) / 25) / log(10_800 / 25)
        return innerRadius + (outerRadius - innerRadius) * part.clamped(to: 0...1)
    }

    private static func point(toward direction: Degrees, radius: Double) -> CGPoint {
        let angle = direction * radiansPerDegree
        return CGPoint(x: center.x + radius * sin(angle), y: center.y - radius * cos(angle))
    }

    /// Moves friends apart who live so close to each other that their circles would overlap.
    private static func separated(_ places: [Place]) -> [Place] {
        var places = places
        for _ in 0..<200 {
            var areSeparate = true
            for first in places.indices {
                for second in places.indices.dropFirst(first + 1) {
                    let dx = (places[second].position.x - places[first].position.x) / minimumSpacing.width
                    let dy = (places[second].position.y - places[first].position.y) / minimumSpacing.height
                    let distance = hypot(dx, dy)
                    guard distance < 1 else { continue }
                    areSeparate = false
                    // Two friends in the same place get apart in any direction.
                    let angle = distance > 0.001 ? atan2(dy, dx) : Double(first + 3 * second)
                    let shift = CGSize(
                        width: (1.02 - distance) / 2 * cos(angle) * minimumSpacing.width,
                        height: (1.02 - distance) / 2 * sin(angle) * minimumSpacing.height
                    )
                    places[first].position.x -= shift.width
                    places[first].position.y -= shift.height
                    places[second].position.x += shift.width
                    places[second].position.y += shift.height
                }
            }
            if areSeparate { break }
            for index in places.indices {
                let offset = offset(of: places[index].position)
                let radius = hypot(offset.width, offset.height).clamped(to: innerRadius...outerRadius)
                places[index].position = point(toward: direction(of: offset), radius: radius)
            }
        }
        return places
    }

    private static func offset(of point: CGPoint) -> CGSize {
        CGSize(width: point.x - center.x, height: point.y - center.y)
    }

    private static func direction(of offset: CGSize) -> Degrees {
        compassDegrees(atan2(offset.width, -offset.height) / radiansPerDegree)
    }

    private static func drawing(isEmpty: Bool, units: UnitSystem) -> LineDrawing {
        var drawing = LineDrawing()
        let font = StrokeFont(height: 6.5, lineWidth: 0.9)
        for distance in [100, 1000, 5000] {
            let radius = radius(of: Double(distance) / units.distance(1).value)
            drawing.add(.circle(around: center, radius: radius), .line(width: 0.7), .phosphor, opacity: 0.3)
            // The text interrupts the ring.
            let text = distance == 100 ? "\(distance) \(units.distanceSymbol)" : distance.formatted()
            let position = CGPoint(x: center.x, y: center.y + radius - font.height / 2)
            drawing.write(text, at: position, in: font, .dimmedInk, alignment: .center, haloWidth: 6)
        }
        for index in 0..<72 {
            let (direction, isLong) = (Double(index) * 5, index.isMultiple(of: 6))
            let line = [LineDrawing.Element].line(
                from: point(toward: direction, radius: edgeRadius),
                to: point(toward: direction, radius: edgeRadius + (isLong ? 8 : 4))
            )
            drawing.add(line, .line(width: isLong ? 1.3 : 0.8), .phosphor, opacity: isLong ? 0.8 : 0.45)
        }
        if isEmpty {
            for place in freePlaces { drawing.add(freePlace: place) }
        }
        return drawing
    }

    /// Where a friend could still appear, as an example. Nobody lives there.
    private static let freePlaces = [(38, 96), (152, 122), (266, 108)].map { (direction: Degrees, radius: Double) in
        point(toward: direction, radius: radius)
    }

    /// The friends as simple circles, and free places between them for the next ones.
    public func invitationDrawing() -> LineDrawing {
        var drawing = LineDrawing()
        let font = StrokeFont(height: 13, lineWidth: 1.6)
        for place in places {
            let circle = [LineDrawing.Element].circle(around: place.position, radius: Self.placeDiameter / 2)
            // The rings of the dial would cross the letter.
            drawing.add(circle, .area, .background)
            drawing.add(circle, .line(width: 1.6), .ink)
            let position = CGPoint(x: place.position.x, y: place.position.y - font.height / 2)
            drawing.write(place.friend.initial, at: position, in: font, .ink, alignment: .center)
        }
        // Without friends, the dial already shows the free places.
        guard !places.isEmpty else { return drawing }
        for free in Self.freePlaces {
            let isFree = places.allSatisfy { place in
                hypot(place.position.x - free.x, place.position.y - free.y) > Self.placeDiameter + 6
            }
            if isFree { drawing.add(freePlace: free) }
        }
        return drawing
    }
}

// MARK: What moves

extension FriendsDial {
    /// The friends light up when the beam meets them.
    ///
    /// - Parameter beam: Clockwise from north.
    public func echoes(behind beam: Degrees) -> LineDrawing {
        var drawing = LineDrawing()
        for place in places {
            let turn = compassDegrees(beam - Self.direction(of: Self.offset(of: place.position)))
            let glow = exp(-turn / 360 * ScopeDisplay.turnDuration / 0.7)
            guard glow > 0.02 else { continue }
            let circle = [LineDrawing.Element].circle(
                around: place.position,
                radius: Self.placeDiameter / 2 + 7 + 3 * glow
            )
            drawing.add(circle, .line(width: 1 + glow), .flash, opacity: glow)
        }
        return drawing
    }

    /// Lines from the middle to the friends to whom an aircraft flies.
    public func guides(to friends: some Sequence<FriendProfile.ID>) -> LineDrawing {
        let friends = Set(friends)
        var drawing = LineDrawing()
        for place in places where friends.contains(place.id) {
            let offset = Self.offset(of: place.position)
            let (direction, radius) = (Self.direction(of: offset), hypot(offset.width, offset.height))
            let line = [LineDrawing.Element].line(
                from: Self.point(toward: direction, radius: 38),
                to: Self.point(toward: direction, radius: max(38, radius - Self.placeDiameter / 2 - 9))
            )
            drawing.add(line, .dashedLine, .flash)
        }
        return drawing
    }

    /// Returns where a thrown aircraft lands, or `nil` if it falls back to the middle.
    ///
    /// - Parameters:
    ///   - offset: From the middle to where the finger would come to rest.
    ///   - friends: Those to whom the aircraft flies.
    public func target(at offset: CGSize, among friends: some Sequence<FriendProfile.ID>) -> Place? {
        guard hypot(offset.width, offset.height) > 45 else { return nil }
        let (direction, friends) = (Self.direction(of: offset), Set(friends))
        func deviation(of place: Place) -> Degrees {
            abs(signedDegrees(Self.direction(of: Self.offset(of: place)) - direction))
        }
        return places.filter { friends.contains($0.id) && deviation(of: $0) < 40 }
            .min { deviation(of: $0) < deviation(of: $1) }
    }

    /// Returns where a friend is, from the middle.
    public static func offset(of place: Place) -> CGSize { offset(of: place.position) }

    /// Returns an angle for an aircraft that turns its nose to an offset by the shortest way.
    ///
    /// - Parameter angle: The one that it has now. It can be more than a full turn.
    public static func angle(toward offset: CGSize, from angle: Degrees) -> Degrees {
        angle + signedDegrees(direction(of: offset) - angle)
    }
}

extension FriendProfile {
    public var initial: String { name.prefix(1).uppercased() }
}

extension LineDrawing {
    fileprivate mutating func add(freePlace place: CGPoint) {
        add(.circle(around: place, radius: FriendsDial.placeDiameter / 2), .dashedLine, .flash, opacity: 0.8)
    }
}
