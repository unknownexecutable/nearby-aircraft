import Foundation
import NearbyAircraftCore
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftPresentation

@Suite("Poster of the collection", .onSimulatedPhone)
struct CollectionPosterTests {
    /// Runs the app until the user has seen an aircraft.
    @MainActor
    private func collection(on phone: SimulatedPhone) async throws -> CollectionOverview {
        phone.openApp()
        try await phone.wait(20)
        let scene = try #require(phone.app.ownScene)
        let aircraft = try #require(
            scene.flights.first { phone.app.isInView($0.track.address, at: phone.app.clock.now) }
        )
        await phone.app.addSighting(of: aircraft.track.address)
        try await phone.wait(2)
        return try #require(phone.app.collection)
    }

    @Test("shows every type once, whether the user has found it or not")
    func showsAllTypes() throws {
        let phone = try SimulatedPhone()
        try phone.run {
            let collection = try await collection(on: phone)
            let entries = collection.poster(of: nil).flatMap(\.entries)
            #expect(entries.count > 100)
            #expect(entries.count == collection.typeCount)
            #expect(Set(entries.map(\.id)).count == entries.count)
            #expect(Set(collection.entries.map(\.id)).isSubset(of: entries.map(\.id)))
            #expect(entries.count { $0.state == .seen } == collection.seenCount)
            #expect(collection.seenCount == 1)
            try await phone.expectOrderlyExit()
        }
    }

    @Test("leads each part with what the user has seen, then with the most common types")
    func sortsTypes() throws {
        let phone = try SimulatedPhone()
        try phone.run {
            let sections = try await collection(on: phone).poster(of: nil)
            let section = try #require(sections.first { $0.seenCount > 0 })
            #expect(section.entries.first?.state == .seen)
            for section in sections {
                let missing = section.entries.filter { $0.state == .missing }.map(\.type.dailyCount)
                #expect(missing == missing.sorted(by: >))
            }
            try await phone.expectOrderlyExit()
        }
    }

    @Test("contains the types of a set", arguments: CollectionSet.allCases)
    func showsSet(set: CollectionSet) throws {
        let phone = try SimulatedPhone()
        try phone.run {
            let collection = try await collection(on: phone)
            let types = collection.poster(of: set).flatMap(\.entries).map(\.id)
            let progress = try #require(collection.sets.first { $0.kind == set })
            #expect(Set(types) == Set(progress.entries.map(\.id)))
            #expect(progress.isComplete == (progress.seenCount == types.count))
            try await phone.expectOrderlyExit()
        }
    }

    @Test(
        "draws every type inside of its place, and the rare ones in another color",
        arguments: ["A388", "C172", "H60", "B52"]
    )
    func drawsFigures(code: ShortCode) throws {
        let type = try #require(Atlas.bundled.aircraftType(code))
        let figure = PosterFigure(of: CollectionOverview.Entry(type: type, card: nil))
        let points = figure.drawing.shapes.flatMap(\.elements).compactMap(\.end)
        #expect(points.allSatisfy { CGRect(origin: .zero, size: PosterFigure.size).contains($0) })
        let commonColor = CardInk(.common).outline
        #expect(figure.drawing.shapes.contains { $0.color == commonColor } == (type.scarcity == .common))
    }
}
