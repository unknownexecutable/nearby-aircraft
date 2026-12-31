import AppIntents
import NearbyAircraftCore
import NearbyAircraftDemo
import NearbyAircraftPresentation
import SwiftUI
import UIKit

/// The app with simulated traffic, a collection and friends, for designing the pages and for pictures of them.
///
/// The link `nearbyaircraft://widgets` shows what the app looks like outside of its own pages.
@main
struct DemoApp: App {
    @State private var demo: Demo?
    @State private var areWidgetsShown = false
    /// What the user has opened before the demo was ready.
    @State private var pendingLink: URL?

    var body: some Scene {
        WindowGroup {
            Group {
                if let demo {
                    RootView()
                        .environment(demo.model)
                        .sheet(isPresented: $areWidgetsShown) { WidgetGallery(demo: demo) }
                } else {
                    ProgressView("Collecting aircraft").task { await start() }
                }
            }
            .onOpenURL { open($0) }
        }
    }

    private func start() async {
        do {
            let mapServer = URLSessionTransport(userAgent: "NearbyAircraft demo (iOS)")
            let demo = try await Demo(picture: Self.airliner, mapServer: mapServer)
            let model = demo.model
            // For the buttons of the widgets and of Siri's card.
            AppDependencyManager.shared.add(dependency: model)
            let sightOpener = SightOpener { model.open(.sight(nil)) }
            AppDependencyManager.shared.add(dependency: sightOpener)
            model.enterForeground()
            self.demo = demo
        } catch {
            fatalError("The demo cannot start: \(error)")
        }
        if let pendingLink { open(pendingLink) }
    }

    private func open(_ link: URL) {
        guard let demo else {
            pendingLink = link
            return
        }
        if link.host() == "widgets" { areWidgetsShown = true } else { demo.model.open(link) }
    }

    /// What the camera takes: an airliner in a clear sky.
    private static var airliner: Data {
        let size = CGSize(width: 1200, height: 900)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let picture = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(red: 0.29, green: 0.47, blue: 0.7, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            let airliner = UIImage(systemName: "airplane")?.withTintColor(.darkGray)
            airliner?.draw(in: CGRect(x: 540, y: 390, width: 120, height: 110))
        }
        return picture.jpegData(compressionQuality: 0.9) ?? Data()
    }
}
