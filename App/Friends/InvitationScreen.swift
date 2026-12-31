import Foundation
import NearbyAircraftPresentation
import SwiftUI

/// Makes a link with which others can join the group of the user.
struct InvitationScreen: View {
    @Environment(AppModel.self) private var model
    @State private var link: URL?
    @State private var failure: FriendCloudError?
    @State private var isConfirming = false

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                InvitationDial().frame(maxWidth: 260)
                Group {
                    if let link {
                        buttons(for: link)
                    } else if let failure {
                        CloudFailureLabel(failure: failure)
                        Button("Try again") { Task { await show(model.friends.invitation) } }.buttonStyle(.glass)
                    } else {
                        ProgressView().frame(minHeight: 120)
                    }
                }
                .transition(.blurReplace)
            }
            .frame(maxWidth: .infinity)
            .padding(28)
            .animation(.smooth, value: link)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Color(.background))
        .presentationDetents([.fraction(0.72), .large])
        .sensoryFeedback(.success, trigger: link) { _, link in link != nil }
        .task { await show(model.friends.invitation) }
    }

    @ViewBuilder
    private func buttons(for link: URL) -> some View {
        Text("Everybody who opens this link on an iPhone with this app joins your group.")
            .multilineTextAlignment(.center)
        ShareLink(
            item: link,
            message: Text(
                """
                Join my group in Nearby Aircraft. When an aircraft flies from my sky to yours, I can hand it to you. \
                Install the app first, then open this link.
                """
            )
        ) {
            Text.onInk("Send the link").font(.headline).padding(.horizontal, 12)
        }
        .buttonStyle(.glassProminent)
        .controlSize(.large)
        Button("Make a new link", role: .destructive) { isConfirming = true }
            .confirmationDialog("Make a new link?", isPresented: $isConfirming, titleVisibility: .visible) {
                Button("Make a new link", role: .destructive) { Task { await show(model.friends.renewInvitation) } }
            } message: {
                Text("The old one stops working, and everybody has to join your group again.")
            }
    }

    private func show(_ invitation: () async throws(FriendCloudError) -> URL) async {
        (link, failure) = (nil, nil)
        do throws(FriendCloudError) {
            link = try await invitation()
        } catch {
            failure = error
        }
    }
}

/// The friends who are already there, and room for the next ones.
private struct InvitationDial: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        let dial = model.friends.dial(units: model.settings.units)
        ZStack {
            LineDrawingCanvas(drawing: dial.drawing, size: FriendsDial.size)
            if !reducesMotion { DialBeam(dial: dial) }
            LineDrawingCanvas(drawing: dial.invitationDrawing(), size: FriendsDial.size)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}
