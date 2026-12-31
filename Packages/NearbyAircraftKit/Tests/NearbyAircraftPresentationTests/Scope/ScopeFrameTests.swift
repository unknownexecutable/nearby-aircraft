import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

extension LineDrawing.Shape {
    /// The smallest rectangle that contains all points.
    fileprivate var frame: CGRect? {
        let points = elements.compactMap(\.end)
        guard
            let left = points.map(\.x).min(),
            let right = points.map(\.x).max(),
            let top = points.map(\.y).min(),
            let bottom = points.map(\.y).max()
        else { return nil }
        return CGRect(x: left, y: top, width: right - left, height: bottom - top)
    }
}

@Suite("Scope frame")
struct ScopeFrameTests {
    private static let screen = ScopeLayout.Screen(size: CGSize(width: 440, height: 956), topInset: 62, bottomInset: 96)
    private func scene(_ reports: [PositionReport]) -> SkyScene {
        SkyScene(of: TrackSnapshot(of: reports), in: CoverageArea(center: .sanFrancisco, radius: 25), at: .zero)
    }

    private func report(
        _ number: UInt32,
        x: Double,
        y: Double,
        configure: (inout PositionReport) -> Void = { _ in }
    ) -> PositionReport {
        let position = LocalProjection(center: .sanFrancisco).coordinate(of: LocalPoint(x: x, y: y))
        return .test(AircraftAddress(rawValue: number), at: position) { report in
            report.callsign = ShortCode("UAL\(100 + number)")
            configure(&report)
        }
    }

    private func background(range: NauticalMiles = 25, units: UnitSystem = .aviation) -> ScopeBackground {
        ScopeBackground(
            ScopeBackground.Contents(
                location: .sanFrancisco,
                layout: ScopeLayout(Self.screen, range: range),
                units: units
            )
        )
    }

    /// Draws more than a turn, in which the beam meets everything. Returns the last frame and what is around it.
    private func draw(
        _ scene: SkyScene,
        range: NauticalMiles = 25,
        highlighted: UInt32? = nil,
        awaited: Set<UInt32> = [],
        units: UnitSystem = .aviation,
        with renderer: ScopeRenderer = ScopeRenderer()
    ) throws -> (frame: ScopeFrame, surround: LineDrawing) {
        let background = background(range: range, units: units)
        let captions = ScopeCaptions(place: "San Francisco", time: "12:00:00 PM", comingUp: "Coming up") {
            ["\($0) aircraft", "\($1)"]
        }
        var result: (ScopeFrame, LineDrawing)?
        for time in stride(from: 0, through: 5, by: 0.1) {
            let snapshot = ScopeSnapshot(
                background: background,
                scene: scene,
                time: Timestamp(seconds: time),
                date: Date(timeIntervalSinceReferenceDate: time),
                highlighted: highlighted.map(AircraftAddress.init(rawValue:)),
                awaited: Set(awaited.map(AircraftAddress.init(rawValue:)))
            )
            result = (renderer.frame(of: snapshot), renderer.surround(of: snapshot, captions))
        }
        return try #require(result)
    }

    @Test("hides the names that a text would cover in part, and no others")
    func hidesCoveredNames() throws {
        // Around the airport of San Francisco, so that there is not enough room.
        let reports = (0..<14).map { report(UInt32($0), x: Double($0 % 4) * 2.4 - 2, y: Double($0 / 4) * 2.4 - 13) }
        let (background, frame) = (background(), try draw(scene(reports)).frame)
        let texts = frame.targets.compactMap(\.block)
        #expect(!frame.coveredNames.isEmpty)
        for (index, name) in background.nameFrames.enumerated() where !frame.coveredNames.contains(index) {
            #expect(!texts.contains { $0.intersects(name) })
        }
        for index in frame.coveredNames {
            let area = background.nameFrames[index].insetBy(dx: -3, dy: -3)
            #expect(texts.contains { $0.intersects(area) })
        }
        let count = background.nameDrawing(without: []).shapes.count
        #expect(background.nameDrawing(without: frame.coveredNames).shapes.count < count)
        #expect(try draw(scene([])).frame.coveredNames.isEmpty)
    }

    private func frame(
        of scene: SkyScene,
        range: NauticalMiles = 25,
        highlighted: UInt32? = nil,
        awaited: Set<UInt32> = [],
        with renderer: ScopeRenderer = ScopeRenderer()
    ) throws -> ScopeFrame {
        try draw(scene, range: range, highlighted: highlighted, awaited: awaited, with: renderer).frame
    }

    @Test("uses the red only for the closest aircraft")
    func highlightsClosestAircraft() throws {
        let scene = scene([report(1, x: 3, y: 4), report(2, x: -5, y: 3)])
        let plain = try draw(scene)
        #expect(!(plain.frame.drawing.shapes + plain.surround.shapes).contains { $0.color == .highlight })

        let highlighted = try draw(scene, highlighted: 2)
        let position = ScopeLayout(Self.screen, range: 25).viewport.point(of: LocalPoint(x: -5, y: 3))
        // The echoes and the text on the map, and the aircraft in the side view.
        for drawing in [highlighted.frame.drawing, highlighted.surround] {
            let redPoints = drawing.shapes.filter { $0.color == .highlight }.flatMap(\.elements).compactMap(\.end)
            #expect(!redPoints.isEmpty)
            #expect(redPoints.allSatisfy { abs($0.x - position.x) < 130 })
        }
    }

    @Test("lets the last echo of an aircraft glow more brightly than the ones before it")
    func dimsOldEchoes() {
        let viewport = ScopeLayout(Self.screen, range: 25).viewport
        // Those of three turns.
        let echoes = (0..<3).map { turn in
            ScopeDisplay.Echo(
                track: Track(.test()),
                position: LocalPoint(x: 5 + Double(turn), y: 5),
                altitude: .feet(10_000),
                time: Timestamp(seconds: Double(turn) * ScopeDisplay.turnDuration),
                course: [],
                strength: 1
            )
        }
        var drawing = LineDrawing()
        let time = echoes[2].time + 3
        EchoDrawing(viewport: viewport, time: time, highlighted: nil).add(echoes, latest: [echoes[2]], to: &drawing)
        func opacity(of echo: ScopeDisplay.Echo) -> Double {
            let center = viewport.point(of: echo.position)
            return drawing.shapes.filter { shape in
                shape.color == .evening(0.25) && shape.elements.compactMap(\.end).contains { abs($0.x - center.x) < 12 }
            }.map(\.opacity).max() ?? 0
        }
        #expect(opacity(of: echoes[0]) > 0.1)
        #expect(opacity(of: echoes[1]) > opacity(of: echoes[0]))
        #expect(opacity(of: echoes[2]) > opacity(of: echoes[1]) + 0.2)
    }

    @Test("shows how high an aircraft is by its color", arguments: [(1500.0, "low"), (39_500, "high")])
    func colorsByHeight(altitude: Double, name: String) throws {
        let scene = scene([report(1, x: 5, y: 5) { $0.altitude = .feet(altitude) }])
        let drawing = try frame(of: scene).drawing
        let colors = Set(drawing.shapes.map(\.color)).compactMap { color in
            if case .evening(let position) = color { position } else { nil }
        }
        #expect(!colors.isEmpty)
        #expect(colors.allSatisfy { name == "low" ? $0 < 0.1 : $0 > 0.9 })
    }

    @Test("lets the light behind the beam turn from blue to green, and become weaker")
    func beamCools() throws {
        let stops = ScopeBeam.freshLight.sorted { $0.location > $1.location }
        let (first, last) = (try #require(stops.first), try #require(stops.last))
        #expect(first.location == 1)
        #expect(first.color.z > first.color.y)
        #expect(last.color.y > last.color.z)
        #expect(zip(stops, stops.dropFirst()).allSatisfy { $0.opacity > $1.opacity })
        #expect(last.opacity < 0.01)
    }

    @Test("puts corners around the aircraft that the user is waiting for, and prefers their texts")
    func marksAwaitedAircraft() throws {
        let light = report(1, x: 6, y: 0) { $0.type = "C172" }
        let heavy = report(2, x: 7, y: 7) { $0.type = "B77W" }
        let frame = try frame(of: scene([light, heavy]), awaited: [1])
        #expect(frame.targets.map(\.id.rawValue) == [1, 2])
        let position = ScopeLayout(Self.screen, range: 25).viewport.point(of: LocalPoint(x: 6, y: 0))
        let corners = frame.drawing.shapes.filter { $0.style == .line(width: 1.1) && $0.opacity == 0.85 }.flatMap(
            \.elements
        ).compactMap(
            \.end
        )
        #expect(corners.count == 12)
        // The aircraft has moved a little since the beginning.
        #expect(corners.allSatisfy { hypot($0.x - position.x, $0.y - position.y) < 20 })
    }

    @Test("writes the texts beside the echoes without covering anything important")
    func placesBlocks() throws {
        var random = SeededGenerator(seed: 8)
        let reports = (1...60).map { number in
            report(number, x: .random(in: -14...14, using: &random), y: .random(in: -18...18, using: &random))
        }
        let targets = try frame(of: scene(reports), highlighted: 7).targets
        let blocks = targets.compactMap(\.block)
        #expect(blocks.count >= 10)
        #expect(targets.first?.id.rawValue == 7)
        #expect(targets.first?.block != nil)
        for (index, block) in blocks.enumerated() {
            #expect(!blocks[..<index].contains { $0.intersects(block) })
            #expect(!targets.contains { block.contains($0.position) })
            #expect(!block.contains(ScopeLayout(Self.screen, range: 25).viewport.center))
        }
    }

    @Test("prefers an airliner in the distance to a small aircraft nearby")
    func prefersLargeAircraft() throws {
        let light = report(1, x: 6, y: 0) { $0.type = "C172" }
        let heavy = report(2, x: 7, y: 7) { $0.type = "B77W" }
        #expect(try frame(of: scene([light, heavy])).targets.map(\.id.rawValue) == [2, 1])
    }

    @Test("leaves out what is not on the map")
    func respectsRange() throws {
        let scene = scene([report(1, x: 3, y: 3), report(2, x: 0, y: 20)])
        #expect(try frame(of: scene).targets.count == 2)
        #expect(try frame(of: scene, range: 10).targets.map(\.id.rawValue) == [1])
    }

    @Test("finds the aircraft that the user taps, by its echo or by its text")
    func findsTappedAircraft() throws {
        let renderer = ScopeRenderer()
        let scene = scene([report(1, x: 5, y: 5), report(2, x: -8, y: -8)])
        let targets = try frame(of: scene, with: renderer).targets
        #expect(targets.count == 2)
        for target in targets {
            #expect(renderer.aircraft(at: CGPoint(x: target.position.x + 12, y: target.position.y)) == target.id)
            let block = try #require(target.block)
            #expect(renderer.aircraft(at: CGPoint(x: block.midX, y: block.midY)) == target.id)
        }
        #expect(renderer.aircraft(at: CGPoint(x: 5, y: 940)) == nil)
    }

    @Test("lists what flies over the user next")
    func listsPasses() throws {
        // 10 and 5 miles west of the user, flying east at 400 knots.
        let scene = scene([(1, -10, 0), (2, -5, 0.2), (3, 5, 9)].map { report($0, x: $1, y: $2) { $0.type = "B738" } })
        #expect(scene.overheadPasses.map(\.track.address.rawValue) == [2, 1])
        let layout = ScopeLayout(Self.screen, range: 25)
        let list = try draw(scene).surround.shapes.filter { shape in
            shape.elements.compactMap(\.end).allSatisfy { $0.y >= layout.list.minY - 1 } && shape.style != .area
        }
        // The title, and four texts for each aircraft.
        #expect(list.count == 9)
        #expect(list.first?.color == .dimmedInk)
    }

    @Test("shows the aircraft from the side at their altitudes")
    func drawsSideView() throws {
        let layout = ScopeLayout(Self.screen, range: 25)
        func height(_ altitude: Feet) throws -> Double {
            let scene = scene([report(1, x: 3, y: 3) { $0.altitude = .feet(altitude) }])
            let shapes = try draw(scene, highlighted: 1).surround.shapes
            let aircraft = shapes.filter { $0.color == .highlight && $0.style == .area }
            let ys = try #require(aircraft.first).elements.compactMap(\.end?.y)
            return layout.sideView.maxY - ys.reduce(0, +) / Double(ys.count)
        }
        let (low, high) = (try height(10_000), try height(40_000))
        #expect(abs(high / low - 2) < 0.1, "A quarter of the altitude is at half of the height.")
        #expect(high < layout.sideView.height)
    }

    @Test("writes the altitudes in the side view where no aircraft is")
    func placesAltitudes() throws {
        let layout = ScopeLayout(Self.screen, range: 25)
        /// Returns the frame of the text beside the line of 10,000 feet, on which the aircraft flies.
        func label(whenAircraftIsAt x: Double) throws -> CGRect {
            let distance = (x - layout.viewport.center.x) / layout.viewport.pointsPerMile
            let scene = scene([report(1, x: distance, y: 0) { $0.altitude = .feet(10_000) }])
            let labels = try draw(scene).surround.shapes.filter { $0.color == .dimmedInk }.compactMap(\.frame).filter {
                layout.sideView.contains($0)
            }
            #expect(labels.count == 2)
            return try #require(labels.first)
        }
        let usualLabel = try label(whenAircraftIsAt: 300)
        #expect(abs(usualLabel.minX - ScopeLayout.margin) < 2)
        let otherLabel = try label(whenAircraftIsAt: usualLabel.midX)
        #expect(otherLabel.minX > usualLabel.midX + 10)
        #expect(abs(otherLabel.midY - usualLabel.midY) < 0.001)
    }

    @Test("counts only the aircraft on the map")
    func countsVisibleAircraft() throws {
        let scene = scene([report(1, x: 3, y: 3), report(2, x: 0, y: 20), report(3, x: 1, y: 19)])
        let counts = Locked<[Int]>([])
        let captions = ScopeCaptions(place: "", time: "", comingUp: "") { visible, _ in
            counts.withLock { $0.append(visible) }
            return []
        }
        for range in [25, 10] as [NauticalMiles] {
            let layout = ScopeLayout(Self.screen, range: range)
            let background = ScopeBackground(.init(location: .sanFrancisco, layout: layout, units: .aviation))
            let renderer = ScopeRenderer()
            for time in stride(from: 0, through: 5, by: 0.1) {
                let snapshot = ScopeSnapshot(
                    background: background,
                    scene: scene,
                    time: Timestamp(seconds: time),
                    date: Date(timeIntervalSinceReferenceDate: time),
                    highlighted: nil,
                    awaited: []
                )
                _ = renderer.frame(of: snapshot)
                if time == 5 { _ = renderer.surround(of: snapshot, captions) }
            }
        }
        #expect(counts.value == [3, 1])
    }

    @Test("writes only what is known, in round numbers of the user's units")
    func writesValues() {
        let track = Track(.test { ($0.altitude, $0.groundSpeed) = (.feet(6210), nil) })
        #expect(AircraftText(track, track.altitude, .aviation).values == "6,200FT")
        #expect(UnitSystem.metric.scopeText(altitude: 3000 / 0.3048) == "3,000M")
        #expect(UnitSystem.metric.scopeText(altitude: 9000 / 0.3048) == "9,000M")
    }

    @Test("never contains anything that cannot be drawn", arguments: UnitSystem.allCases)
    func isValid(units: UnitSystem) throws {
        let sky = SimulatedSky(count: 300, around: .sanFrancisco, radius: 40, seed: 3)
        let reports = sky.positions(at: Date(timeIntervalSinceReferenceDate: 0)).map {
            $0.report(timestamp: Timestamp.zero)
        }
        let (frame, surround) = try draw(scene(reports), highlighted: 1, units: units)
        #expect(frame.targets.count > 20)
        for shape in frame.drawing.shapes + surround.shapes {
            #expect((0...1).contains(shape.opacity))
            #expect(shape.elements.compactMap(\.end).allSatisfy { $0.x.isFinite && $0.y.isFinite })
            let isMove = if case .move = shape.elements.first { true } else { false }
            #expect(isMove)
        }
    }
}
