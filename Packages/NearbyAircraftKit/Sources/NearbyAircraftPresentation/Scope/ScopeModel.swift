import Foundation
import NearbyAircraftCore
import Observation

/// What the scope shows, and what the user does with it.
@MainActor @Observable
public final class ScopeModel {
    /// `nil` until the size of the screen and the location of the user are known.
    private(set) var background: ScopeBackground?
    /// From the antenna to the edge of the screen. The user turns the switch from one to the next.
    public private(set) var range: NauticalMiles
    /// The radius of the observed area.
    private(set) var maximumRange: NauticalMiles
    var units: UnitSystem { didSet { updateBackground() } }

    public let renderer = ScopeRenderer()
    @ObservationIgnored private let core: AircraftCore
    private var screen: ScopeLayout.Screen?
    @ObservationIgnored private var baseMap: BaseMap?
    @ObservationIgnored private var backgroundTask: Task<Void, Never>?
    /// The beam in the hand of the user, or the last time they had it.
    private var turn: BeamTurn?
    /// Where the finger was last, as seen from the antenna.
    @ObservationIgnored private var fingerDirection: Degrees?

    init(core: AircraftCore, settings: AppSettings) {
        self.core = core
        range = Double(settings.core.radius)
        maximumRange = Double(settings.core.radius)
        units = settings.units
    }

    public var isReady: Bool { background != nil }

    /// Also known while there is nothing to show yet.
    private var layout: ScopeLayout? { screen.map { ScopeLayout($0, range: range) } }

    /// Where the antenna is, or `nil` until the size of the screen is known.
    public var center: CGPoint? { layout?.viewport.center }

    /// Of the side view and the list, below the map.
    public var lowerAreaHeight: Double { layout.map { $0.lowerArea.height } ?? 0 }

    /// How far the buttons are from the edge of the screen in landscape.
    public var sideInset: Double { screen?.sideInset ?? 0 }

    /// Of the captions above the map, from the top of the screen.
    public var captionsHeight: Double { layout.map { $0.leadingCaption.maxY } ?? 0 }

    /// Keeps the scope up to date while it is visible.
    public func run() async {
        // The radar can disappear while the user holds the beam, for example when they open the map with another finger.
        (turn, fingerDirection) = (nil, nil)
        await withDiscardingTaskGroup { group in
            group.addTask { await self.observeBaseMap() }
            group.addTask { await self.observeScene() }
        }
    }

    private func observeBaseMap() async {
        for await map in core.baseMap.values {
            baseMap = map
            updateBackground()
        }
    }

    private func observeScene() async {
        for await _ in core.scene.values { updateBackground() }
    }

    public func resize(to screen: ScopeLayout.Screen) {
        guard screen != self.screen else { return }
        self.screen = screen
        updateBackground()
    }

    // MARK: Range

    /// The positions of the range switch, the smallest one first.
    private var ranges: [NauticalMiles] {
        [2, 5, 10, 25, 50, 100].filter { $0 < 0.9 * maximumRange } + [maximumRange]
    }

    func setRange(_ range: NauticalMiles, maximum: NauticalMiles) {
        (self.range, maximumRange) = (range, maximum)
        updateBackground()
    }

    public func zoomIn() {
        ranges.last { $0 < range }.map { range = $0 }
        updateBackground()
    }

    public func zoomOut() {
        ranges.first { $0 > range }.map { range = $0 }
        updateBackground()
    }

    // MARK: Drawing

    /// Returns what to draw at a point in time, or `nil` if the location of the user is not known yet.
    func snapshot(
        at time: Timestamp,
        highlighted: AircraftAddress?,
        awaited: Set<AircraftAddress>
    ) -> ScopeSnapshot? {
        background.map { background in
            let turn = turn?.state(at: core.environment.clock.date(of: time))
            let time = time + (turn?.lead ?? 0)
            return ScopeSnapshot(
                background: background,
                scene: core.scene.value,
                time: time,
                date: core.environment.clock.date(of: time),
                highlighted: highlighted,
                awaited: awaited,
                turn: turn
            )
        }
    }

    // MARK: Turning the beam

    /// The user turns the beam with a finger.
    ///
    /// - Parameter start: Where the finger has touched the screen.
    public func turnBeam(from start: CGPoint, to point: CGPoint) {
        guard let center, let background else { return }
        let direction = atan2(point.x - center.x, center.y - point.y) / radiansPerDegree
        defer { fingerDirection = direction }
        if let last = fingerDirection {
            turn?.turn(by: signedDegrees(direction - last))
        } else if hypot(start.x - center.x, start.y - center.y) > 30, start.y < background.layout.lowerArea.minY {
            // Closer to the antenna, every movement would be a large turn.
            let clock = core.environment.clock
            let validity = (core.scene.value?.timestamp).map { $0 + SkyScene.validity - clock.now } ?? 0
            let last = turn?.state(at: clock.date)
            turn = BeamTurn(
                at: clock.date,
                count: last?.count ?? 0,
                direction: last?.direction,
                maximumLead: min(300, validity)
            )
        }
    }

    /// The user has put a second finger on the screen, or lifted the only one.
    public func letGoOfBeam(isFingerLifted: Bool = true) {
        turn?.letGo(at: core.environment.clock.date)
        if isFingerLifted { fingerDirection = nil }
    }

    public var isBeamHeld: Bool { turn?.isHeld == true }

    /// When the beam turns by itself again. Far in the future while the user holds it.
    public var beamReturnDate: Date { turn.map { $0.returnDate ?? .distantFuture } ?? .distantPast }

    /// Returns where the beam points, and the time of the sky that it shows.
    func beam(at time: Timestamp) -> (direction: Degrees, time: Timestamp) {
        let date = core.environment.clock.date(of: time)
        guard let turn = turn?.state(at: date) else { return (ScopeDisplay.beamDirection(at: date), time) }
        return (turn.direction, time + turn.lead)
    }

    /// How often the user has turned the beam.
    public var turnCount: Double { isBeamHeld ? turn?.count ?? 0 : 0 }

    /// Whether the predictions do not reach farther.
    public var isBeamAtEnd: Bool { isBeamHeld && turn?.isAtEnd == true }

    private var contents: ScopeBackground.Contents? {
        guard let screen, screen.size.width > 1, let area = core.scene.value?.area else { return nil }
        return ScopeBackground.Contents(
            location: area.center,
            layout: ScopeLayout(screen, range: range),
            map: baseMap,
            units: units
        )
    }

    /// Creates a new background if necessary. This takes some milliseconds, in which the old one remains on the screen.
    private func updateBackground() {
        guard backgroundTask == nil, contents != background?.contents else { return }
        backgroundTask = core.environment.startMainTask { [self] in
            while let contents, contents != background?.contents { background = await Self.background(with: contents) }
            backgroundTask = nil
        }
    }

    /// Does not run on the main actor.
    private nonisolated static func background(with contents: ScopeBackground.Contents) async -> ScopeBackground {
        ScopeBackground(contents)
    }
}
