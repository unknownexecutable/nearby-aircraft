import Foundation
import NearbyAircraftCore

extension CardFace {
    /// A small card for a target of the day. It is filled as soon as the user has reached the target.
    ///
    /// - Parameter label: What the target asks for, in one or two words.
    public init(of target: DailyTarget, label: String) {
        let state: State = target.solution == nil ? .onRadar : .seen
        self.init(thumbnailWithLabel: label) { center, drawing in
            func add(_ elements: [LineDrawing.Element]) { Self.add(elements, state, lineWidth: 1, to: &drawing) }
            func addAircraft(_ type: ShortCode, around center: CGPoint = center, size: Double = 66) {
                guard let type = Atlas.bundled.aircraftType(type) else { return }
                add(Silhouette(of: type).elements(around: center, size: size))
            }
            switch target.goal {
            case .type(let type): addAircraft(type)
            case .airline(let code):
                add(Self.tailFin.map { $0.mapPoints { CGPoint(x: center.x + 62 * $0.x, y: center.y + 62 * $0.y) } })
                drawing.write(
                    code.string,
                    at: CGPoint(x: center.x + 7, y: center.y + 4),
                    in: StrokeFont(height: 11, lineWidth: 1.3),
                    state == .seen ? .background : .ink,
                    alignment: .center
                )
            case .feature(.highAltitude):
                for (index, opacity) in [0.9, 0.55, 0.3].enumerated() {
                    let y = center.y + 8 + 8 * Double(index)
                    drawing.add(
                        .line(from: CGPoint(x: center.x - 26, y: y), to: CGPoint(x: center.x + 26, y: y)),
                        .line(width: 1),
                        .phosphor,
                        opacity: opacity
                    )
                }
                addAircraft("GLF6", around: CGPoint(x: center.x, y: center.y - 16), size: 34)
            case .feature(let feature): addAircraft(feature.example)
            case .newRareType:
                drawing.write(
                    "?",
                    at: CGPoint(x: center.x, y: center.y - 17),
                    in: StrokeFont(height: 34, lineWidth: state == .seen ? 5 : 2),
                    .ink,
                    alignment: .center
                )
            }
        }
    }

    /// From the left, with a height of 1.
    private static let tailFin = StrokeFont.elements(
        ofPath:
            "M-.5 .5C-.32 .42 -.2 .25 -.1 .05L.12 -.42C.15 -.48 .18 -.5 .24 -.5L.42 -.5C.46 -.5 .48 -.48 .48 -.44L.5 .5Z"
    )
}

extension DailyTarget.Feature {
    /// A type that everybody recognizes.
    fileprivate var example: ShortCode {
        switch self {
        case .airliner: "B738"
        case .widebody: "B77W"
        case .fourEngines: "B744"
        case .turboprop: "AT76"
        case .businessJet, .highAltitude: "GLF6"
        case .helicopter: "H60"
        case .military: "C17"
        }
    }
}
