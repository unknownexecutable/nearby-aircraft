import Foundation
import NearbyAircraftCore
import Observation

/// What everybody in a call sees on the scope.
public struct SharedScope: Sendable, Codable, Hashable {
    /// The surroundings of the one who has started it, whose location is rounded.
    package var area: CoverageArea
    package var range: NauticalMiles
    /// The aircraft that somebody points at.
    package var selection: AircraftAddress?
    /// Who has changed it last, and how many changes there have been.
    private var author: UUID
    private var changeCount = 0

    package init(area: CoverageArea, range: NauticalMiles, author: UUID) {
        self.area = area
        self.range = range
        self.author = author
    }

    /// Two people can change it at the same time. Then the same change has to win everywhere.
    func isNewer(than other: SharedScope) -> Bool {
        (changeCount, author.uuidString) > (other.changeCount, other.author.uuidString)
    }

    /// Returns the same scope if nothing changes.
    func changed(by author: UUID, _ change: (inout SharedScope) -> Void) -> SharedScope {
        var new = self
        change(&new)
        if new != self { (new.author, new.changeCount) = (author, changeCount + 1) }
        return new
    }
}

/// A call with friends in which everybody sees the same scope. The app uses SharePlay.
@MainActor @Observable
public final class ScopeCall {
    public private(set) var scope: SharedScope
    public private(set) var participantCount = 1
    /// Whether the user shows their own surroundings.
    public let isHost: Bool

    private let user = UUID()
    private let send: (SharedScope) -> Void
    private let onLeave: () -> Void

    public init(
        _ scope: SharedScope,
        isHost: Bool,
        send: @escaping (SharedScope) -> Void,
        onLeave: @escaping () -> Void
    ) {
        self.scope = scope
        self.isHost = isHost
        self.send = send
        self.onLeave = onLeave
    }

    /// Has to be called with everything that the others send.
    public func receive(_ other: SharedScope) { if other.isNewer(than: scope) { scope = other } }

    public func participantCountDidChange(to count: Int) {
        // Whoever has just joined only knows how it has begun.
        if count > participantCount { send(scope) }
        participantCount = count
    }

    /// Changes what everybody sees.
    func show(_ change: (inout SharedScope) -> Void) {
        let new = scope.changed(by: user, change)
        guard new != scope else { return }
        scope = new
        send(new)
    }

    public func leave() { onLeave() }
}
