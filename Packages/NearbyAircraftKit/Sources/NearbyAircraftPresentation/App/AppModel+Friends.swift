import Foundation
import NearbyAircraftCore

extension AppModel {
    /// Reaches the friends every few minutes while the app is open. In between, iCloud tells when something has changed.
    func keepFriendsUpToDate() async {
        repeat { await friends.synchronize() } while (try? await clock.sleep(for: 300)) != nil
    }

    func friendsDidChange(_ change: FriendsChange) async {
        // The notification can come before the user has unlocked the device after a restart.
        guard readStorage() else { return }
        if case .invitation(let failure) = change {
            show(.friends)
            friends.invitationFailure = failure
        }
        await friends.synchronize()
    }

    // MARK: Handoffs

    private var announcedHandoffs: [Handoff.ID] {
        services.value([Handoff.ID].self, for: .announcedHandoffs) ?? []
    }

    /// The aircraft that friends have handed off and that the user does not know yet.
    private var newHandoffs: [FriendsModel.IncomingHandoff] {
        let announced = announcedHandoffs
        return friends.incomingHandoffs.filter { !announced.contains($0.id) }
    }

    private func didAnnounce(_ handoff: FriendsModel.IncomingHandoff) {
        let current = Set(friends.incomingHandoffs.map(\.id))
        services.setValue(announcedHandoffs.filter(current.contains) + [handoff.id], for: .announcedHandoffs)
    }

    /// Shows the aircraft that friends have handed off while the app is open.
    func announceHandoffs() async {
        for await isRunning in friends.isSynchronizing.values where !isRunning {
            for handoff in newHandoffs { await show(.handoff(handoff)) { didAnnounce(handoff) } }
        }
    }

    /// Notifies the user of the aircraft that friends have handed off, if the app is not open.
    func notifyOfHandoffs() async {
        guard !isInForeground else { return }
        // Another call may have announced some of them in the meantime.
        for handoff in newHandoffs where !announcedHandoffs.contains(handoff.id) {
            didAnnounce(handoff)
            // iCloud can be late.
            if handoff.handoff.viewDate > clock.date { await services.notify(of: handoff) }
        }
    }
}
