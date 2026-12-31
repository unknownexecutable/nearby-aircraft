/// How a type looks from above, if it differs from most others of its airframe.
///
/// `Tools/atlas/type_shapes.csv` assigns the types to the shapes by these names.
package enum AircraftShape: String, Sendable, CaseIterable {
    /// Among the light aircraft, most have a low wing.
    case highWing
    case biplane
    case glider
    /// The small wing is at the nose, and the propeller at the back.
    case canard
    case canardAndTail  // Piaggio Avanti
    case flyingWing
    case delta  // Mirage 2000
    case canardDelta  // Eurofighter
    case sweptWing  // MiG-15
    case straightWing  // L-39
    case twinBoom  // Cessna 337
    /// Jets with the engines at the tail, such as the CRJ.
    case rearEngines
    case enginesOnWing  // HondaJet
    case tandemRotors  // Chinook
    case crossedRotors  // K-Max
    case tiltingRotors  // Osprey
    case multirotor
    case airship
    case balloon
    case parachute
}
