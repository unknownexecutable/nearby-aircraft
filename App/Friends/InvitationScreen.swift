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
        VStack(spacing: 24) {
            if let link {
                Text("Everybody who opens this link on an iPhone with this app joins your group.")
                    .multilineTextAlignment(.center)
                ShareLink(item: link) { Text.onInk("Send the link") }.buttonStyle(.glassProminent)
                Button("Make a new link", role: .destructive) { isConfirming = true }
                    .confirmationDialog("Make a new link?", isPresented: $isConfirming, titleVisibility: .visible) {
                        Button("Make a new link", role: .destructive) {
                            Task { await show(model.friends.renewInvitation) }
                        }
                    } message: {
                        Text("The old one stops working, and everybody has to join your group again.")
                    }
            } else if let failure {
                CloudFailureLabel(failure: failure)
                Button("Try again") { Task { await show(model.friends.invitation) } }.buttonStyle(.glass)
            } else {
                ProgressView()
            }
        }
        .padding(32)
        .presentationDetents([.medium])
        .task { await show(model.friends.invitation) }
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
