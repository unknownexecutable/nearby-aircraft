/// What a notification is about. In the settings of a Focus, the user chooses which ones may appear.
public enum NotificationKind: String, Sendable, CaseIterable {
    case alert
    /// An aircraft of a rare type comes into view soon.
    case rareType
    /// The followed flight comes into view in a minute, or has landed.
    case followedFlight
    case handoff
    case spaceStation
    case day

    /// Whether it is worth nothing later. iOS then shows it at once, even if the user receives the others as a summary.
    public var isUrgent: Bool { self != .day }
}

/// A button of a notification about an aircraft.
public enum NotificationAction: String, Sendable, CaseIterable {
    case lookUp
    case follow
}
