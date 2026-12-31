import NearbyAircraftPresentation
import SwiftUI

extension Color {
    init(_ color: LineDrawing.Color) {
        let components = color.components
        self.init(red: components.x, green: components.y, blue: components.z)
    }
}
