import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI

/// The friends around the user. An aircraft that flies to one of them waits in the middle, and a flick hands it off.
struct FriendsDialView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @State private var offers: [FriendsModel.Offer] = []
    /// Of the aircraft from the middle, in points of the drawing.
    @State private var offset = CGSize.zero
    @State private var angle = 0.0
    @State private var isFlying = false
    @GestureState private var isHeld = false
    /// The friend to whom the finger points.
    @State private var aim: FriendProfile.ID?
    @State private var arrival: Arrival?
    @State private var failure: Failure?

    /// An aircraft that has just reached a friend.
    private struct Arrival: Equatable {
        let aircraft: AircraftAddress
        let friend: FriendProfile.ID
        let text: LocalizedStringResource
    }

    var body: some View {
        let dial = model.friends.dial(units: model.settings.units)
        VStack(spacing: 14) {
            GeometryReader { geometry in
                let scale = geometry.size.width / FriendsDial.size.width
                ZStack {
                    LineDrawingCanvas(drawing: dial.drawing, size: FriendsDial.size)
                    if !reducesMotion { DialBeam(dial: dial) }
                    if let offer = offers.first {
                        LineDrawingCanvas(
                            drawing: dial.guides(to: aim.map { [$0] } ?? offer.recipients.map(\.id)),
                            size: FriendsDial.size
                        )
                        .opacity(isFlying ? 0 : 1)
                    }
                    ForEach(dial.places) { place in
                        let recipient = offers.first?.recipients.first { $0.id == place.id }
                        PlaceButton(
                            place: place,
                            isRecipient: recipient != nil,
                            isAimedAt: aim == place.id,
                            hasReceived: arrival?.friend == place.id
                        ) {
                            if let offer = offers.first, let recipient { handOff(offer, to: recipient, at: place) }
                        }
                        .position(x: place.position.x * scale, y: place.position.y * scale)
                    }
                    if let offer = offers.first {
                        OfferedAircraft(offer: offer, angle: angle)
                            .scaleEffect(isFlying ? 0.3 : aim == nil ? 1 : 1.12)
                            .offset(x: offset.width * scale, y: offset.height * scale)
                            .gesture(drag(offer, on: dial, scale: scale))
                            .accessibilityActions {
                                ForEach(offer.recipients) { recipient in
                                    if let place = dial.places.first(where: { $0.id == recipient.id }) {
                                        Button("Hand off to \(recipient.friend.name)") {
                                            handOff(offer, to: recipient, at: place)
                                        }
                                    }
                                }
                            }
                            .transition(.scale(scale: 0.2).combined(with: .opacity))
                            .id(offer.id)
                    }
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: 400)
            caption(for: dial)
                .font(.subheadline)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .contentTransition(.opacity)
        }
        .sensoryFeedback(.selection, trigger: aim) { _, new in new != nil }
        // iOS can also end the gesture, for example when a call comes in.
        .onChange(of: isHeld) { if !isHeld, !isFlying { returnToMiddle() } }
        .alert(for: $failure)
        .foregroundTask {
            repeat {
                let new = await model.friends.offers()
                // The aircraft must not change while the finger holds it.
                if offset == .zero, !isFlying { show(new) }
            } while (try? await Task.sleep(for: .seconds(15))) != nil
        }
    }

    @ViewBuilder
    private func caption(for dial: FriendsDial) -> some View {
        if let arrival {
            Text(arrival.text).fontWeight(.semibold)
        } else if let offer = offers.first {
            VStack(spacing: 2) {
                Text(offer.name).fontWeight(.semibold)
                let names = offer.recipients.map(\.friend.name).formatted(.list(type: .or))
                Text("Flick it to \(names). It flies there.").foregroundStyle(.secondary)
            }
        } else if !dial.places.isEmpty {
            Text("Nothing in your sky flies to a friend at the moment.").foregroundStyle(.secondary)
        } else {
            Text("Friends who share their area appear here, in the direction in which they live.")
                .foregroundStyle(.secondary)
        }
    }

    private func drag(_ offer: FriendsModel.Offer, on dial: FriendsDial, scale: Double) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($isHeld) { _, isHeld, _ in isHeld = true }
            .onChanged { drag in
                guard !isFlying else { return }
                let offset = CGSize(width: drag.translation.width / scale, height: drag.translation.height / scale)
                self.offset = offset
                withAnimation(.spring(duration: 0.35, bounce: 0.3)) {
                    aim = dial.target(at: offset, among: offer.recipients.map(\.id))?.id
                    if hypot(offset.width, offset.height) > 8 {
                        angle = FriendsDial.angle(toward: offset, from: angle)
                    }
                }
            }
            .onEnded { drag in
                guard !isFlying else { return }
                let end = CGSize(
                    width: drag.predictedEndTranslation.width / scale,
                    height: drag.predictedEndTranslation.height / scale
                )
                if let place = dial.target(at: end, among: offer.recipients.map(\.id)),
                    let recipient = offer.recipients.first(where: { $0.id == place.id })
                {
                    handOff(offer, to: recipient, at: place)
                }
            }
    }

    private func returnToMiddle() {
        withAnimation(.spring(duration: 0.5, bounce: 0.45)) {
            (offset, aim) = (.zero, nil)
            if let offer = offers.first { angle = offer.angle(from: angle) }
        }
    }

    private func handOff(
        _ offer: FriendsModel.Offer,
        to recipient: FriendsModel.Recipient,
        at place: FriendsDial.Place
    ) {
        guard !isFlying else { return }
        let target = FriendsDial.offset(of: place)
        Haptics.play(.handOff)
        model.play(.handOff)
        withAnimation(.snappy(duration: 0.25)) { angle = FriendsDial.angle(toward: target, from: angle) }
        withAnimation(.spring(duration: 0.52, bounce: 0.05)) {
            (isFlying, offset) = (true, target)
        } completion: {
            withAnimation(.spring(duration: 0.5, bounce: 0.4)) {
                arrival = Arrival(
                    aircraft: offer.id,
                    friend: place.id,
                    text: recipient.arrivalText(of: offer, model.clock)
                )
                aim = nil
                show(offers.filter { $0.id != offer.id })
            }
            Task {
                do {
                    try await model.friends.handOff(to: recipient)
                } catch {
                    arrival = nil
                    failure = Failure("The aircraft could not be handed off.", error)
                }
                try? await Task.sleep(for: .seconds(6))
                withAnimation { if arrival?.aircraft == offer.id { arrival = nil } }
            }
        }
    }

    /// Puts the first aircraft into the middle.
    private func show(_ new: [FriendsModel.Offer]) {
        if new.first?.id != offers.first?.id || isFlying {
            (offset, isFlying) = (.zero, false)
            angle = new.first?.angle(from: 0) ?? 0
        }
        withAnimation(.spring(duration: 0.5, bounce: 0.3)) { offers = new }
    }
}

extension FriendsModel.Offer {
    fileprivate var name: LocalizedStringResource {
        if let type = Atlas.bundled.aircraftType(track.type) { "\(type.name), \(track.name)" } else { "\(track.name)" }
    }

    /// The angle for the heading that is closest to another angle.
    fileprivate func angle(from angle: Double) -> Double {
        let heading = (track.heading ?? 0) * .pi / 180
        return FriendsDial.angle(toward: CGSize(width: sin(heading), height: -cos(heading)), from: angle)
    }
}

extension FriendsModel.Recipient {
    fileprivate func arrivalText(of offer: FriendsModel.Offer, _ clock: CoreClock) -> LocalizedStringResource {
        view.time > clock.now
            ? "\(friend.name) gets \(offer.track.name), and can see it at \(view.timeText(clock))."
            : "\(friend.name) gets \(offer.track.name), and can see it now."
    }
}

/// The beam of the radar, and the friends whom it meets.
struct DialBeam: View {
    let dial: FriendsDial

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { timeline in
            let direction = ScopeBeam.direction(at: timeline.date)
            ZStack {
                BeamGlow(direction: direction, stops: ScopeBeam.haze).clipShape(.circle).padding(6)
                BeamGlow(direction: direction, stops: ScopeBeam.freshLight)
                    .mask { LineDrawingCanvas(drawing: dial.drawing, size: FriendsDial.size) }
                    .blendMode(.plusLighter)
                LineDrawingCanvas(drawing: dial.echoes(behind: direction), size: FriendsDial.size)
            }
        }
        .accessibilityHidden(true)
    }
}

private struct PlaceButton: View {
    let place: FriendsDial.Place
    /// Whether the aircraft in the middle flies there.
    let isRecipient: Bool
    let isAimedAt: Bool
    let hasReceived: Bool
    let action: @MainActor () -> Void
    @Environment(AppModel.self) private var model

    var body: some View {
        Button(action: action) {
            ZStack {
                if hasReceived {
                    Image(systemName: "checkmark").transition(.scale.combined(with: .opacity))
                } else {
                    Text(place.friend.initial).transition(.scale.combined(with: .opacity))
                }
            }
            .font(.system(.headline, design: .rounded))
            .frame(width: FriendsDial.placeDiameter, height: FriendsDial.placeDiameter)
            .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(glass.interactive(isRecipient), in: .circle)
        .overlay { ProgressRing(fraction: place.friend.streakFraction, lineWidth: 2.5).padding(-4) }
        .scaleEffect(isAimedAt ? 1.25 : 1)
        .background { if hasReceived { Pulse() } }
        .overlay(alignment: .bottom) {
            Text(place.friend.name)
                .font(.caption2)
                .foregroundStyle(isRecipient ? .primary : .secondary)
                .fixedSize()
                .offset(y: 19)
                .accessibilityHidden(true)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .allowsHitTesting(isRecipient)
        .accessibilityLabel(place.friend.name)
        .accessibilityValue(
            Text("\(model.settings.units.text(distance: place.distance)) \(place.direction.compassText)")
        )
    }

    private var glass: Glass {
        hasReceived
            ? .regular.tint(Color(.evening(0.55))) : isRecipient ? .regular.tint(Color(.flash).opacity(0.3)) : .regular
    }
}

/// A ring that becomes larger and disappears.
private struct Pulse: View {
    @State private var isOver = false

    var body: some View {
        Circle()
            .stroke(Color(.flash), lineWidth: isOver ? 0.5 : 3)
            .scaleEffect(isOver ? 2.6 : 1)
            .opacity(isOver ? 0 : 1)
            .onAppear { withAnimation(.easeOut(duration: 0.9)) { isOver = true } }
            .accessibilityHidden(true)
    }
}

/// The aircraft that the user can throw. Its nose points to where it flies.
private struct OfferedAircraft: View {
    let offer: FriendsModel.Offer
    let angle: Double

    var body: some View {
        let type = Atlas.bundled.aircraftType(offer.track.type)
        ZStack {
            Circle().stroke(Color(.flash).opacity(0.7), lineWidth: 1).frame(width: 66, height: 66)
            Group {
                if let type {
                    let portrait = AircraftPortrait(of: type, at: offer.track.altitude)
                    LineDrawingCanvas(drawing: portrait.drawing, size: AircraftPortrait.size)
                        .shadow(color: Color(portrait.color).opacity(0.6), radius: 6)
                } else {
                    Image(systemName: "airplane").rotationEffect(.degrees(-90)).font(.title)
                }
            }
            .frame(width: 62, height: 62)
            .rotationEffect(.degrees(angle))
        }
        .frame(width: 84, height: 84)
        .contentShape(.circle)
        .accessibilityElement()
        .accessibilityLabel(Text(offer.name))
    }
}
