import Foundation

/// Words in the letters of the radar, for a view that draws them line by line.
public struct Lettering: Sendable {
    public let elements: [LineDrawing.Element]
    public let size: CGSize
    public let lineWidth: Double

    public init(_ text: String, height: Double, lineWidth: Double) {
        let font = StrokeFont(height: height, lineWidth: lineWidth)
        elements = font.elements(of: text, at: .zero)
        size = CGSize(width: font.width(of: text), height: height)
        self.lineWidth = lineWidth
    }
}
