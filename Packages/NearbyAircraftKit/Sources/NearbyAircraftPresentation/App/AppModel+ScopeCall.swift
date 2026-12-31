import Foundation
import NearbyAircraftCore

extension AppModel {
    /// The surroundings of the friend who shows them to the user.
    var visitedArea: CoverageArea? { scopeCall.flatMap { $0.isHost ? nil : $0.scope.area } }

    /// Whether the scope shows the sky above a friend. Then the user can neither see nor hear the aircraft on it.
    public var isVisitingFriend: Bool { visitedArea != nil }

    /// The surroundings of the user, which are rounded like everything that leaves the device.
    private var ownArea: CoverageArea? {
        core.ownLocation.map {
            CoverageArea(center: $0.rounded(stepsPerDegree: 100), radius: Double(settings.core.radius))
        }
    }

    /// Shows the scope of the user to everybody in the current call.
    public func startScopeCall() async {
        // Right after the first launch, it is not known where the user is.
        guard let ownArea else {
            problem = .scopeNotShown
            return
        }
        do {
            try await services.startScopeCall(SharedScope(area: ownArea, range: scope.range, author: UUID()))
        } catch {
            problem = .scopeNotShown
            core.environment.logError("The scope cannot be shown to others: \(error)")
        }
    }

    func scopeCallDidChange(to call: ScopeCall?) {
        scopeCall = call
        scopeCalls.send(call)
        if let call {
            isMapShown = false
            show(.radar)
            scope.setRange(call.scope.range, maximum: call.scope.area.radius)
        } else {
            resetScopeRange()
        }
        core.visit(visitedArea)
        moveMapToUser()
    }

    func resetScopeRange() {
        let radius = Double(settings.core.radius)
        scope.setRange(radius, maximum: radius)
    }

    func followScopeCalls() async { for await call in scopeCalls.values { if let call { await follow(call) } } }

    /// Keeps the scope of the user and those of the others the same, until the end of a call.
    private func follow(_ call: ScopeCall) async {
        // What was last the same everywhere, and the page of the user at that time.
        var last: (shared: SharedScope, selection: AircraftAddress?)?
        while scopeCall === call {
            if let last, last.shared != call.scope {
                follow(call.scope, from: last.shared)
            } else {
                // What is different has been changed by the user.
                call.show { shared in
                    shared.range = scope.range
                    if let last, last.selection != selectedAircraft { shared.selection = selectedAircraft }
                    if call.isHost, let ownArea, !ownArea.isSimilar(to: shared.area) { shared.area = ownArea }
                }
                last = (call.scope, selectedAircraft)
            }
            last?.shared = call.scope
            guard (try? await clock.sleep(for: 0.5)) != nil else { return }
        }
    }

    private func follow(_ new: SharedScope, from old: SharedScope) {
        scope.setRange(new.range, maximum: new.area.radius)
        guard new.area != old.area else { return }
        core.visit(visitedArea)
        moveMapToUser()
    }

    private var selectedAircraft: AircraftAddress? {
        if case .aircraft(let address) = page { address } else { nil }
    }
}

extension CoverageArea {
    /// Whether the others do not notice the difference.
    fileprivate func isSimilar(to other: CoverageArea) -> Bool {
        radius == other.radius && center.distance(to: other.center) < 1
    }
}
