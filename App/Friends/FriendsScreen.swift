import GroupActivities
import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI

/// The points of the user and their friends this week, and what the friends have found.
struct FriendsScreen: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var friends = model.friends
        NavigationStack {
            if model.friends.hasJoined {
                List {
                    Section { FriendsDialView() }
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 8, trailing: 0))
                    if let failure = model.friends.failure { CloudFailureLabel(failure: failure) }
                    let race = model.friends.race
                    Section {
                        if let race { RaceLabel(race: race) }
                        ForEach(model.friends.standings) { StandingRow(standing: $0) }
                        Button("Invite friends", systemImage: "person.badge.plus") { model.page = .invitation }
                            .disabled(model.friends.isLeaving)
                    } header: {
                        HStack {
                            Text("This week")
                            Spacer()
                            if let race { Text("^[\(race.remainingDays) day](inflect: true) left") }
                        }
                    }
                    if !model.friends.news.isEmpty {
                        Section("Found by friends") {
                            ForEach(model.friends.news) { news in
                                Button {
                                    model.page = news.types.first.map { .card($0.code) }
                                } label: {
                                    NewsRow(news: news)
                                }
                            }
                        }
                    }
                    WatchTogetherSection()
                    MembershipSection()
                }
                .refreshable { await model.friends.synchronize() }
                .scrollContentBackground(.hidden)
                .background(Color(.background))
                .navigationTitle("Friends")
            } else {
                JoinForm().navigationTitle("Friends")
            }
        }
        .alert(
            "You could not join the group",
            isPresented: $friends.invitationFailure.isPresented,
            presenting: friends.invitationFailure
        ) { _ in
            Button("OK") {}
        } message: {
            Text($0.text)
        }
    }
}

/// Whom the user can overtake next, or who follows them.
private struct RaceLabel: View {
    let race: FriendsModel.Race

    var body: some View {
        Label {
            Group {
                if race.lead == 0 {
                    Text("Level with \(race.rival)")
                } else if race.lead > 0 {
                    Text("^[\(race.lead) point](inflect: true) ahead of \(race.rival)")
                } else {
                    Text("^[\(-race.lead) point](inflect: true) behind \(race.rival)")
                }
            }
            .contentTransition(.numericText(value: Double(race.lead)))
        } icon: {
            Image(systemName: race.lead > 0 ? "flag.checkered" : "arrow.up.right").foregroundStyle(Color(.flash))
        }
        .font(.headline)
        .animation(.snappy, value: race.lead)
    }
}

private struct StandingRow: View {
    let standing: FriendsModel.Standing

    var body: some View {
        let profile = standing.profile
        HStack(spacing: 14) {
            Text(standing.rank, format: .number).foregroundStyle(.secondary).monospacedDigit()
            Text(profile.initial)
                .font(.system(.headline, design: .rounded))
                .frame(width: 40, height: 40)
                .overlay { ProgressRing(fraction: profile.streakFraction) }
                .accessibilityHidden(true)
            VStack(alignment: .leading) {
                Text(profile.name).font(.headline)
                Text("^[\(profile.typeCount) type](inflect: true), ^[\(profile.streak) day](inflect: true) in a row")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                LineDrawingCanvas(drawing: RaceLine(of: standing).drawing, size: RaceLine.size)
                    .accessibilityHidden(true)
            }
            Spacer()
            Text(standing.points, format: .number)
                .font(.system(.title2, design: .rounded, weight: .semibold))
                .monospacedDigit()
                .contentTransition(.numericText(value: Double(standing.points)))
        }
        .animation(.snappy, value: standing.points)
        .listRowBackground(standing.isUser ? Color.secondary.opacity(0.2) : nil)
        .accessibilityElement(children: .combine)
    }
}

private struct NewsRow: View {
    let news: FriendsModel.News

    var body: some View {
        HStack(spacing: 14) {
            if let type = news.types.first {
                LineDrawingCanvas(drawing: PosterFigure(of: type).drawing, size: PosterFigure.size)
                    .frame(width: 56)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading) {
                HStack {
                    Text(news.friend.name).font(.headline)
                    Spacer()
                    Text(news.date, format: Date.RelativeFormatStyle(allowedFields: [.day], presentation: .named))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                let names = news.types.prefix(2).map(\.name).formatted(.list(type: .and))
                let otherCount = news.types.count - 2
                Text(otherCount > 0 ? "\(names), and \(otherCount) more" : "\(names)")
            }
        }
        .accessibilityElement(children: .combine)
    }
}

extension FriendProfile {
    var initial: String { name.prefix(1).uppercased() }
}

/// Shows the radar of the user to everybody in a FaceTime call.
private struct WatchTogetherSection: View {
    @Environment(AppModel.self) private var model
    @StateObject private var call = GroupStateObserver()

    var body: some View {
        Section {
            Button("Show my radar", systemImage: "shareplay") { Task { await model.startScopeCall() } }
                .disabled(!call.isEligibleForGroupSession || model.scopeCall != nil)
        } footer: {
            Text(
                """
                During a FaceTime call, everybody can look at the same radar. It is the sky above you, so they can see where \
                you are, to about half a mile.
                """
            )
        }
    }
}

/// What the friends see of the user.
private struct MembershipSection: View {
    @Environment(AppModel.self) private var model
    @FocusState private var isEditingName: Bool
    @State private var isConfirming = false
    /// Why the user is still a member.
    @State private var failure: FriendCloudError?

    var body: some View {
        @Bindable var friends = model.friends
        Section {
            Group {
                TextField("Your name", text: $friends.name)
                    .focused($isEditingName)
                    .onChange(of: isEditingName) { if !isEditingName { friends.shareName() } }
                Toggle("Share your area", isOn: $friends.sharesPlace)
                Button("Leave", role: .destructive) { isConfirming = true }
                    .confirmationDialog("Leave all groups?", isPresented: $isConfirming, titleVisibility: .visible) {
                        Button("Leave", role: .destructive, action: leave)
                    } message: {
                        Text("Your points and finds disappear from the phones of your friends. Your own group ends.")
                    }
                    .alert("You are still in your groups", isPresented: $failure.isPresented, presenting: failure) {
                        _ in
                        Button("OK") {}
                    } message: {
                        Text($0.text)
                    }
            }
            .disabled(friends.isLeaving)
        } header: {
            Text("You")
        } footer: {
            if friends.isLeaving {
                Text("The app is leaving your groups. Without iCloud, it goes on later.")
            } else if friends.isPlaceStillShared {
                Text("Your friends still see your area. That ends as soon as iCloud is available again.")
            } else {
                Text(
                    """
                    Everybody in your groups then sees where you watch the sky, to about 6 miles, and can hand off aircraft \
                    that fly to you. Leave before you delete the app. Otherwise, your friends keep what you have shared.
                    """
                )
            }
        }
    }

    private func leave() {
        Task {
            do throws(FriendCloudError) {
                try await model.friends.leave()
            } catch {
                failure = error
            }
        }
    }
}

private struct JoinForm: View {
    @Environment(AppModel.self) private var model
    @State private var name = ""

    var body: some View {
        Form {
            Section { FriendsDialView() }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 8, trailing: 0))
            Section {
                TextField("Your name", text: $name)
                Button("Continue", systemImage: "arrow.right") {
                    Task { await model.friends.join(as: name.trimmingCharacters(in: .whitespaces)) }
                }
                .disabled(model.friends.isJoining || name.trimmingCharacters(in: .whitespaces).isEmpty)
            } header: {
                Text("Watch the sky with friends")
            } footer: {
                Text(
                    """
                    Compare your points every week, see what the others find, and hand off aircraft that fly to them. \
                    Everybody in a group sees the names, points and finds of the others. From the finds, they can tell in \
                    which region you are. Everything is stored in iCloud.
                    """
                )
            }
            if let failure = model.friends.failure { CloudFailureLabel(failure: failure) }
        }
        .scrollContentBackground(.hidden)
        .background(Color(.background))
    }
}

/// Says why the app cannot reach the friends.
struct CloudFailureLabel: View {
    let failure: FriendCloudError

    var body: some View {
        Label {
            Text(failure.text)
        } icon: {
            Image(systemName: "exclamationmark.icloud")
        }
    }
}

extension FriendCloudError {
    fileprivate var text: LocalizedStringResource {
        switch self {
        case .noAccount: "Sign in to iCloud in the Settings app."
        case .isFull: "There is no space left in your iCloud."
        case .isGroupFull: "There is no space left in the iCloud of the friend who has started the group."
        case .unavailable: "iCloud is not available at the moment."
        }
    }
}
