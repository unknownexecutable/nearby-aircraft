import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

@Suite("Base map source")
struct BaseMapSourceTests {
    /// Returns the map that the real server has sent for a location.
    private func recordedMap(_ name: String, around center: Coordinate) throws -> BaseMap {
        let body = try TestFiles.recordedBaseMap(name)
        return try BaseMap.Part.allCases.reduce(BaseMap(center: center, radius: 25)) { map, part in
            try BaseMapSource.adding(part, from: body, to: map)
        }
    }

    private struct LinesReference: Decodable {
        enum Part: String, Decodable { case shores, roads, lakes }

        let map: String
        let part: Part
        /// The number of points of each line, and the longitude and the latitude of the first one.
        let lines: [[Double]]
    }

    @Test("reads the lines of the reference data")
    func readsLines() throws {
        let references: [LinesReference] = try TestFiles.reference("base-map-lines")
        for reference in references {
            let map = try recordedMap(reference.map, around: Coordinate(clampingLatitude: 0, longitude: 0))
            let lines =
                switch reference.part {
                case .shores: map.shores
                case .roads: map.roads
                case .lakes: map.lakes
                }
            let starts = try #require(lines).map { [Double($0.count), $0[0].longitude, $0[0].latitude] }
            #expect(!reference.lines.isEmpty)
            for line in reference.lines { #expect(starts.contains(line), "\(reference.map) \(reference.part)") }
        }
    }

    /// The lengths do not contain the edges, which are 132, 160 and 171 miles long.
    @Test(
        "leaves out the edges of the query, where the server has cut off the land",
        arguments: [("sf", 37.8, -122.4, 770), ("la", 34.18, -118.35, 55), ("seattle", 47.6, -122.1, 467)]
    )
    func leavesOutEdges(name: String, latitude: Degrees, longitude: Degrees, length: NauticalMiles) throws {
        let map = try recordedMap(name, around: Coordinate(clampingLatitude: latitude, longitude: longitude))
        let segments = try #require(map.shores).flatMap { zip($0, $0.dropFirst()) }.map { $0.distance(to: $1) }
        #expect(abs(segments.reduce(0, +) - length) < 1)
        #expect(segments.allSatisfy { $0 < 4 })
    }

    @Test("knows the edges of the land only together with the lakes")
    func providesShoreCorners() throws {
        var map = BaseMap(center: Coordinate(clampingLatitude: 40, longitude: -100), radius: 25)
        map.shores = []
        #expect(map.shoreCorners == nil)
        map.lakes = []
        let (southWest, northEast) = try #require(map.shoreCorners)
        #expect(southWest.latitude < 40 && southWest.longitude < -100)
        #expect(northEast.latitude > 40 && northEast.longitude > -100)
    }

    @Test("skips towns with invalid values")
    func skipsInvalidEntries() throws {
        let body = Data(
            """
            {"result":[{"town":"San_Francisco,-122.42,37.77 ,1,1 Washington,_D.C.,-77.04,38.91 Nowhere,500,1"}]}
            """.utf8
        )
        let empty = BaseMap(center: Coordinate(clampingLatitude: 0, longitude: 0), radius: 25)
        let map = try BaseMapSource.adding(.shoresAndTowns, from: body, to: empty)
        #expect(map.towns.map(\.name) == ["San Francisco", "Washington, D.C."])
        #expect(map.missingParts == [.roads, .lakes])
    }

    @Test("loads each part once a month and tells the server only the general area")
    func loadsParts() throws {
        let simulation = Simulation()
        let network = SimulatedNetwork(simulation.clock, sky: SimulatedSky(aircraft: []))
        network.baseMap = try TestFiles.recordedBaseMap("sf")
        let folder = try TemporaryFolder()
        let source = BaseMapSource(RequestGateway(network, in: folder, simulation.environment))
        for location in [(37.774929, -122.419416), (37.79, -122.39)] {
            let map = try simulation.run {
                let location = Coordinate(clampingLatitude: location.0, longitude: location.1)
                var map = BaseMapSource.emptyMap(for: CoverageArea(center: location, radius: 25))
                for part in map.missingParts { map = try await source.load(part, of: map, priority: .immediate) }
                return map
            }
            #expect(map.center == Coordinate(clampingLatitude: 37.8, longitude: -122.4))
            #expect(map.missingParts.isEmpty)
            #expect(map.towns.count > 5)
        }
        #expect(network.requests(to: .baseMaps).count == 3)
        #expect(network.violations.isEmpty)
    }
}
