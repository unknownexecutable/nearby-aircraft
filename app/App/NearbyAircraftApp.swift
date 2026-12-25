import SwiftUI
import WidgetKit

@main
struct NearbyAircraftApp: App {
    var body: some Scene {
        WindowGroup { HomeView().preferredColorScheme(.dark) }
    }
}

/// Keeps the radar in the app going: a new look every 20 seconds, and the pictures between.
@MainActor
final class Radar: ObservableObject {
    @Published var frames: [Frame] = []
    @Published var trouble: String?
    @Published var isAllowed = Finder.shared.isAllowed
    let canvas = CGSize(width: 342, height: 554)
    let choice = Choice()
    private var isBusy = false

    func look(isTap: Bool = false) async {
        guard Finder.shared.isAllowed, !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        trouble = await Engine.shared.refresh(choice, isTap: isTap)
        let next = await Engine.shared.frames(choice, family: "extraLarge", size: canvas)
        if !next.isEmpty { frames = next }
    }
}

struct HomeView: View {
    @StateObject private var radar = Radar()
    @Environment(\.scenePhase) private var phase
    @State private var isHelpOpen = false

    var body: some View {
        ZStack {
            Color(css: "#050506").ignoresSafeArea()
            if radar.isAllowed { scope } else { welcome }
        }
        .foregroundStyle(Color(css: "#F2EFE6"))
        .onReceive(NotificationCenter.default.publisher(for: .placeChanged)) { _ in
            radar.isAllowed = Finder.shared.isAllowed
            Task { await radar.look(isTap: true); WidgetCenter.shared.reloadAllTimelines() }
        }
        .task(id: phase) {
            while phase == .active, !Task.isCancelled {
                await radar.look()
                try? await Task.sleep(nanoseconds: 20_000_000_000)
            }
        }
        .sheet(isPresented: $isHelpOpen) { AddWidget().presentationDetents([.medium]) }
    }

    private var scope: some View {
        GeometryReader { room in
            let scale = min(room.size.width / radar.canvas.width, (room.size.height - 56) / radar.canvas.height)
            VStack(spacing: 0) {
                TimelineView(.explicit(radar.frames.map(\.date))) { time in
                    if let frame = radar.frames.last(where: { $0.date <= time.date }) ?? radar.frames.first {
                        PieceView(piece: frame.root, choice: radar.choice) { Task { await radar.look(isTap: true) } }
                            .frame(width: radar.canvas.width, height: radar.canvas.height, alignment: .topLeading)
                            .clipped()
                    } else {
                        ProgressView().frame(width: radar.canvas.width, height: radar.canvas.height)
                    }
                }
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: radar.canvas.width * scale, height: radar.canvas.height * scale, alignment: .topLeading)
                Button("Add it to your Home Screen") { isHelpOpen = true }
                    .font(.system(size: 15, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var welcome: some View {
        VStack(spacing: 18) {
            Text("Nearby Aircraft").font(.system(size: 34, weight: .bold)).fontWidth(.condensed)
            Text("A live radar of the planes around you. It needs your location to know which sky to show. Only a rounded position is sent, to find the aircraft and the map.")
                .font(.system(size: 17)).multilineTextAlignment(.center).opacity(0.75)
            Button {
                if Finder.shared.manager.authorizationStatus == .notDetermined { Finder.shared.manager.requestWhenInUseAuthorization() } else if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            } label: {
                Text("Show my sky").font(.system(size: 17, weight: .semibold)).foregroundStyle(.black).padding(.horizontal, 28).frame(minHeight: 50).background(Color(css: "#F2EFE6"), in: Capsule())
            }
        }
        .padding(28)
    }
}

struct AddWidget: View {
    private let steps = ["Touch and hold an empty spot on your Home Screen.", "Tap Edit, then Add Widget.", "Search for Nearby Aircraft and choose the wide size.", "Touch and hold the widget and tap Edit Widget to change the radius."]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Add the widget").font(.system(size: 24, weight: .bold))
            ForEach(0 ..< steps.count, id: \.self) { i in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("\(i + 1)").font(.system(size: 17, weight: .bold)).foregroundStyle(Color(css: "#F23A4E"))
                    Text(steps[i]).font(.system(size: 17))
                }
            }
            Spacer()
            Text("Aircraft: adsb.lol. Map: © OpenStreetMap contributors.").font(.system(size: 13)).opacity(0.6)
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
