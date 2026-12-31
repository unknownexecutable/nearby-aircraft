import Foundation
import NearbyAircraftCore
import Testing

@testable import NearbyAircraftPresentation

@Suite("Card")
struct CardFaceTests {
    private let texts = CardFace.Texts(
        scarcity: "Uncommon",
        dailyCount: ("164", "Worldwide a day"),
        engines: "4 engines",
        contact: ["Seen", "Dec 28, 2026 2:12 PM", "N263SG  3.2 NM  34,000 ft"],
        postmark: ["Dec 28", "Seen", "2026"]
    )

    private func type(_ code: ShortCode) throws -> AircraftType { try #require(Atlas.bundled.aircraftType(code)) }

    private func bounds(of drawing: LineDrawing) -> CGRect {
        drawing.shapes.flatMap(\.elements).flatMap(\.points).reduce(CGRect.null) { bounds, point in
            bounds.union(CGRect(origin: point, size: .zero))
        }
    }

    private func isFilled(_ face: CardFace) -> Bool {
        face.drawing.shapes.contains { $0.style == .silhouette && $0.color != .background }
    }

    @Test("shows everything inside its frame", arguments: CardFace.State.allCases)
    func fitsIntoFrame(state: CardFace.State) throws {
        for code in ["B744", "V22", "H60", "GLID", "B2", "SHIP", "BALL"] as [ShortCode] {
            for face in [CardFace(of: try type(code), state, texts), CardFace(thumbnailOf: try type(code), state)] {
                #expect(CGRect(origin: .zero, size: face.size).contains(bounds(of: face.drawing)), "\(code)")
                #expect(isFilled(face) == (state == .seen), "\(code)")
            }
        }
    }

    @Test("shows a photo of the user in the place of the silhouette")
    func showsPhoto() throws {
        let texts = CardFace.Texts(
            scarcity: "Rare",
            dailyCount: ("12", "Per day"),
            engines: "4 engines",
            contact: ["Seen"],
            photo: "N747BA  Dec 28, 2026"
        )
        let face = CardFace(of: try type("B744"), .seen, texts, hasPhoto: true)
        let frame = try #require(face.photoFrame)
        #expect(!isFilled(face))
        #expect(CGRect(origin: .zero, size: face.size).contains(frame))
        for size in [CGSize(width: 1200, height: 900), CGSize(width: 900, height: 1200)] {
            let place = try #require(face.placement(ofPhoto: size))
            // It covers the frame, but is not larger than necessary.
            #expect(min(place.width - frame.width, place.height - frame.height).magnitude < 0.001)
            #expect(max(place.midX - frame.midX, place.midY - frame.midY).magnitude < 0.001)
            #expect(place.width > frame.width - 0.001 && place.height > frame.height - 0.001)
            #expect(abs(place.width / place.height - size.width / size.height) < 0.001)
        }
        #expect(CardFace(of: try type("B744"), .seen, texts).placement(ofPhoto: face.size) == nil)
    }

    @Test("makes long names narrower")
    func fitsLongName() throws {
        let longest = try #require(Atlas.bundled.aircraftTypes.values.max { $0.name.count < $1.name.count })
        let face = CardFace(of: longest, .seen, texts)
        #expect(CGRect(origin: .zero, size: face.size).contains(bounds(of: face.drawing)))
    }

    @Test("of a target is filled as soon as the user has reached it")
    func showsTarget() {
        let goals =
            [.type("B744"), .airline("BAW"), .newRareType] + DailyTarget.Feature.allCases.map(DailyTarget.Goal.feature)
        for goal in goals {
            let open = CardFace(of: DailyTarget(goal: goal, difficulty: .easy), label: "Target")
            let reached = CardFace(of: DailyTarget(goal: goal, difficulty: .easy, solutions: ["BAW1"]), label: "Target")
            #expect(!isFilled(open), "\(goal)")
            #expect(isFilled(reached) || goal == .newRareType, "\(goal)")
            #expect(CGRect(origin: .zero, size: open.size).contains(bounds(of: open.drawing)), "\(goal)")
        }
    }

    // MARK: Silhouettes

    @Test("has a silhouette for every type, as large as the square around it")
    func hasSilhouettes() {
        for type in Atlas.bundled.aircraftTypes.values {
            let points = Silhouette(of: type).elements.flatMap(\.points)
            let size = points.reduce(0) { max($0, abs($1.x), abs($1.y)) }
            #expect(abs(size - 0.5) < 0.03, "\(type.code)")
        }
    }

    @Test(
        "draws as many engines as the aircraft has",
        arguments: [
            ("B738", 2), ("B744", 4), ("C130", 4), ("C172", 0), ("MD11", 3), ("B722", 3), ("IL62", 4), ("SF50", 1),
            ("F900", 3), ("CRJ9", 2), ("P180", 2),
        ]
    )
    func drawsEngines(code: String, count: Int) throws {
        let engines = Planform(of: try type(ShortCode(code))).engines
        #expect(engines.reduce(0) { $0 + ($1.x == 0 ? 1 : 2) } == count)
    }

    @Test("puts the engines and the wings where they are")
    func placesParts() throws {
        func planform(_ code: ShortCode) throws -> Planform { Planform(of: try type(code)) }
        // The engines of a CRJ are behind its wing, those of a 737 in front of it.
        #expect(try #require(try planform("CRJ9").engines.first).front > 0.1)
        #expect(try #require(try planform("B738").engines.first).front < 0)
        // A Cessna has its wing above the cabin and a Piper below it, further back.
        #expect(try planform("C172").wing.front < planform("M600").wing.front)
        #expect(try planform("GLID").wing.halfSpan > 1)
        // A Eurofighter has a small wing at the nose and no tail, and a Mirage has neither.
        #expect(try #require(try planform("EUFI").otherWing).front < planform("EUFI").wing.front)
        #expect(try planform("EUFI").tail == nil)
        #expect(try planform("MIR2").otherWing == nil)
        #expect(try planform("C337").boomDistance != nil)
    }

    @Test(
        "draws the rotors of helicopters",
        arguments: [("R44", 2), ("AS50", 3), ("H60", 4), ("A139", 5), ("H47", 6), ("V22", 6)]
    )
    func drawsRotors(code: String, bladeCount: Int) throws {
        // Every blade is a rectangle that is much longer than wide.
        let outlines = Silhouette(of: try type(ShortCode(code))).elements.split { $0 == .close }
        let blades = outlines.filter { outline in
            let points = outline.flatMap(\.points)
            guard points.count == 4 else { return false }
            let sides = zip(points, points.dropFirst()).map { hypot($1.x - $0.x, $1.y - $0.y) }.sorted()
            return sides[2] > 6 * sides[0]
        }
        #expect(blades.count == bladeCount)
    }

    @Test("engraves only aircraft that the user has seen", arguments: CardFace.State.allCases)
    func engravesSeenTypes(state: CardFace.State) throws {
        let face = CardFace(of: try type("B744"), state, texts)
        #expect(face.engraving.shapes.isEmpty == (state != .seen))
    }

    @Test("has more colors, the rarer the type is")
    func hasInkByScarcity() {
        func variety(_ scarcity: AircraftType.Scarcity) -> Double {
            let colors = CardInk(scarcity).colors(tilt: 0)
            return zip(colors, colors.dropFirst()).map { ($1 - $0).sum(abs) }.reduce(0, +)
        }
        #expect(variety(.veryRare) > 2 * variety(.common))
    }

    @Test(
        "lets the ink change without a step while the user tilts the device",
        arguments: AircraftType.Scarcity.allCases
    )
    func movesInk(scarcity: AircraftType.Scarcity) {
        let ink = CardInk(scarcity)
        #expect(zip(ink.colors(tilt: -1), ink.colors(tilt: 1)).contains { ($0 - $1).sum(abs) > 0.05 })
        for tilt in stride(from: -1, to: 1, by: 0.02) {
            for (color, next) in zip(ink.colors(tilt: tilt), ink.colors(tilt: tilt + 0.02)) {
                #expect((next - color).sum(abs) < 0.1)
            }
        }
    }
}

extension LineDrawing.Element {
    /// Including the control points of curves, which are never inside a curve.
    fileprivate var points: [CGPoint] {
        switch self {
        case .move(let point), .line(let point): [point]
        case .curve(let end, let control1, let control2): [end, control1, control2]
        case .close: []
        }
    }
}

extension SIMD3<Double> {
    fileprivate func sum(_ transform: (Double) -> Double) -> Double { transform(x) + transform(y) + transform(z) }
}
