// Units are aliases and not types of their own. The flight model combines them in almost every line, and conversions
// would hide its formulas.

public typealias NauticalMiles = Double
/// An altitude above sea level, or a height or length if a name says so.
public typealias Feet = Double
public typealias Knots = Double
/// Headings are true and count clockwise from north.
public typealias Degrees = Double
public typealias FeetPerMinute = Double

package let radiansPerDegree = Double.pi / 180
package let feetPerNauticalMile = 6076.0
let feetPerMeter = 3.28084

/// Wraps an angle to the range from -180 up to, but not including, 180.
package func signedDegrees(_ degrees: Degrees) -> Degrees {
    (degrees.truncatingRemainder(dividingBy: 360) + 540).truncatingRemainder(dividingBy: 360) - 180
}

/// Wraps an angle to the range from 0 up to, but not including, 360.
public func compassDegrees(_ degrees: Degrees) -> Degrees {
    let remainder = degrees.truncatingRemainder(dividingBy: 360)
    let positive = remainder < 0 ? remainder + 360 : remainder
    // Adding 360 to a tiny negative number yields exactly 360.
    return positive >= 360 ? 0 : positive
}
