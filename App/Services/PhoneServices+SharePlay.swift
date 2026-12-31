import Combine
@preconcurrency import GroupActivities
import NearbyAircraftPresentation
import OSLog

/// Watching the same scope during a FaceTime call.
struct ScopeActivity: GroupActivity {
    static let activityIdentifier = (Bundle.main.bundleIdentifier ?? "") + ".scope"

    /// What the one who has started it shows at the beginning.
    let scope: SharedScope

    var metadata: GroupActivityMetadata {
        var metadata = GroupActivityMetadata()
        metadata.title = String(localized: "Aircraft on the radar")
        metadata.type = .generic
        return metadata
    }
}

extension PhoneServices {
    private struct ActivationError: Error {}

    func startScopeCall(_ scope: SharedScope) async throws {
        startedScope = scope
        let activity = ScopeActivity(scope: scope)
        // iOS asks whether the user wants to share it or see it alone.
        guard await activity.prepareForActivation() == .activationPreferred else { return }
        guard try await activity.activate() else { throw ActivationError() }
    }

    /// Takes part in every activity that somebody in a call starts.
    func observeScopeCalls() async {
        for await session in ScopeActivity.sessions() {
            scopeCallTask?.cancel()
            scopeCallTask = Task { await takePart(in: session) }
        }
    }

    private func takePart(in session: GroupSession<ScopeActivity>) async {
        let messenger = GroupSessionMessenger(session: session)
        let start = session.activity.scope
        let isHost = start == startedScope
        let call = ScopeCall(start, isHost: isHost) { scope in
            Task {
                do {
                    try await messenger.send(scope)
                } catch {
                    Logger.app.notice(
                        "The others do not receive a change: \(String(describing: error), privacy: .public)"
                    )
                }
            }
        } onLeave: {
            // Nobody should see where the host is after they have stopped showing it.
            if isHost { session.end() } else { session.leave() }
        }
        onScopeCall(call)
        let messages = Task { for await (scope, _) in messenger.messages(of: SharedScope.self) { call.receive(scope) } }
        let participants = Task {
            for await participants in session.$activeParticipants.values {
                call.participantCountDidChange(to: participants.count)
            }
        }
        session.join()
        for await state in session.$state.values { if case .invalidated = state { break } }
        messages.cancel()
        participants.cancel()
        if Task.isCancelled {
            // Another session has begun, and its call is already shown.
            call.leave()
        } else {
            onScopeCall(nil)
        }
    }
}
