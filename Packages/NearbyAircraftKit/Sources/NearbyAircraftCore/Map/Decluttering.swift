import Foundation

/// Selects the aircraft to show where there is not enough room for all.
enum Decluttering {
    struct Candidate: Sendable {
        let track: Track
        /// In the projection of the map.
        let position: LocalPoint
        /// Has to be shown.
        let isPinned: Bool
        /// The picture on the screen contains the aircraft.
        let wasShown: Bool
        /// The aircraft is on the screen and not only in the margin around it.
        let isVisible: Bool
        fileprivate let priority: Int

        init(track: Track, position: LocalPoint, isPinned: Bool, wasShown: Bool, isVisible: Bool) {
            self.track = track
            self.position = position
            self.isPinned = isPinned
            self.wasShown = wasShown
            self.isVisible = isVisible
            priority = track.mapPriority
        }
    }

    static let maximumCount = 1500
    /// In points.
    private static let minimumDistance = 7.0
    /// Aircraft that are already shown can be closer together. Otherwise they would flicker when the distance between two of
    /// them is close to the limit.
    private static let shownDistanceFactor = 0.6

    /// Returns the most important aircraft that keep a distance from each other, the most important one at the end.
    static func select(_ candidates: [Candidate], milesPerPoint: Double) -> [Candidate] {
        let spacing = minimumDistance * milesPerPoint
        var selection: [Candidate] = []
        var grid = NeighborGrid(cellSize: spacing)
        for index in candidates.indices.sorted(by: { isMoreImportant(candidates[$0], candidates[$1]) }) {
            let candidate = candidates[index]
            if !candidate.isPinned {
                guard selection.count < maximumCount else { break }
                let distance = candidate.wasShown ? spacing * shownDistanceFactor : spacing
                if grid.containsPoint(near: candidate.position, within: distance) { continue }
            }
            selection.append(candidate)
            grid.insert(candidate.position)
        }
        return selection.reversed()
    }

    /// The address breaks ties. Without a fixed order, aircraft would appear and disappear only because all have moved a
    /// little.
    private static func isMoreImportant(_ a: Candidate, _ b: Candidate) -> Bool {
        if a.isPinned != b.isPinned { return a.isPinned }
        if a.priority != b.priority { return a.priority > b.priority }
        if a.wasShown != b.wasShown { return a.wasShown }
        return a.track.address < b.track.address
    }
}

extension Track {
    /// Aircraft in distress come first, then the military, then large aircraft.
    var mapPriority: Int {
        if isInDistress { return 9 }
        if isMilitary { return 8 }
        if altitude.isGround { return 0 }
        return switch airframe {
        case .fourEngineAirliner, .jetTransport, .propellerTransport, .longWing: 7
        case .widebody, .fighter: 6
        case .narrowbody: 5
        case .businessJet: 4
        case .propellerAirliner, .helicopter: 3
        case .lightTwin: 2
        case .lightSingle: 1
        }
    }
}

/// Finds out whether there is a point close to another one.
///
/// The plane is divided into square cells that are as large as the search distance. All points within the distance are then in
/// the same cell or in one of the eight cells around it.
private struct NeighborGrid {
    let cellSize: Double
    private var cells: [SIMD2<Int>: [LocalPoint]] = [:]

    init(cellSize: Double) { self.cellSize = cellSize }

    private func cell(of point: LocalPoint) -> SIMD2<Int> {
        SIMD2(Int((point.x / cellSize).rounded(.down)), Int((point.y / cellSize).rounded(.down)))
    }

    mutating func insert(_ point: LocalPoint) { cells[cell(of: point), default: []].append(point) }

    /// - Parameter distance: At most the size of a cell.
    func containsPoint(near point: LocalPoint, within distance: Double) -> Bool {
        let center = cell(of: point)
        for x in -1...1 {
            for y in -1...1 {
                let neighbors = cells[center &+ SIMD2(x, y)] ?? []
                if neighbors.contains(where: { hypot($0.x - point.x, $0.y - point.y) < distance }) { return true }
            }
        }
        return false
    }
}
