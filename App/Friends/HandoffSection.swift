import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI

/// The friends to whom an aircraft flies.
struct HandoffSection: View {
    let aircraft: AircraftAddress
    let recipients: [FriendsModel.Recipient]

    var body: some View {
        Section("Flies to your friends") {
            ForEach(recipients) { HandoffRow(aircraft: aircraft, recipient: $0) }
        }
    }
}

private struct HandoffRow: View {
    let aircraft: AircraftAddress
    let recipient: FriendsModel.Recipient
    @Environment(AppModel.self) private var model
    @State private var failure: Failure?

    var body: some View {
        LabeledContent {
            switch model.friends.handoffState(of: aircraft, to: recipient.friend) {
            case nil: Button("Hand off", action: handOff).buttonStyle(.bordered)
            case .waiting: Text("Waiting for iCloud")
            case .shared: Label("Handed off", systemImage: "checkmark")
            }
        } label: {
            Text(recipient.friend.name)
            Text("In view at \(recipient.view.timeText(model.clock))")
        }
        .alert(for: $failure)
    }

    private func handOff() {
        Task {
            do {
                try await model.friends.handOff(to: recipient)
            } catch {
                failure = Failure("The aircraft could not be handed off.", error)
            }
        }
    }
}

/// The aircraft that friends have handed off to the user.
struct IncomingHandoffSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let handoffs = model.friends.incomingHandoffs
        if !handoffs.isEmpty {
            Section("From your friends") {
                ForEach(handoffs) { incoming in
                    let handoff = incoming.handoff
                    Button {
                        model.page = .aircraft(handoff.aircraft)
                    } label: {
                        LabeledContent {
                            Text("\(handoff.timeText), \(handoff.azimuth.compassText)").monospacedDigit()
                        } label: {
                            Text(handoff.typeName)
                            Text("\(handoff.name), from \(incoming.sender.name)")
                        }
                    }
                }
            }
        }
    }
}

extension Handoff {
    /// The name of the flight if the type is unknown.
    var typeName: String { Atlas.bundled.aircraftType(type)?.name ?? name }

    /// The time of day at which the aircraft comes into view.
    var timeText: String { viewDate.formatted(date: .omitted, time: .shortened) }
}
