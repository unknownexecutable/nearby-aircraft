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

    init(core: AircraftCore, settings: AppSettings) {
        self.core = core
        range = Double(settings.core.radius)
        maximumRange = Double(settings.core.radius)
        units = settings.units
    }

    public var isReady: Bool { background != nil }

    /// Where the antenna is, or `nil` until the size of the screen is known.
    public var center: CGPoint? { screen.map { ScopeLayout($0, range: range).viewport.center } }

    /// Of the side view and the list, below the map.
    public var lowerAreaHeight: Double { background.map { $0.layout.lowerArea.height } ?? 0 }

    /// Of the captions above the map, from the top of the screen.
    public var captionsHeight: Double { background.map { $0.layout.leadingCaption.maxY } ?? 0 }

    /// Keeps the scope up to date while it is visible.
    public func run() async {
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
            ScopeSnapshot(
                background: background,
                scene: core.scene.value,
                time: time,
                date: core.environment.clock.date(of: time),
                highlighted: highlighted,
                awaited: awaited
            )
        }
    }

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
