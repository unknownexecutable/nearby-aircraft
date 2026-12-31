import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

@Suite("Receiver of the user")
struct ReceiverPollerTests {
    private let device: TestDevice

    init() throws { device = try TestDevice() }

    private func makeCore(receiver: String = "raspberrypi.local") -> AircraftCore {
        var settings = CoreSettings()
        settings.receiverAddress = receiver
        return device.makeCore(settings: settings)
    }

    private var requests: [Date] { device.network.requests(to: .receiver) }

    @Test("is found wherever its software has the list", arguments: ["/tar1090", "/skyaware", ""])
    func findsList(folder: String) throws {
        device.network.receiverFolder = folder
        let core = makeCore()
        try device.run(core) {
            #expect(core.receiverStatus.value == nil)
            try device.advance(by: 2)
            guard case .receiving(let count) = core.receiverStatus.value else {
                Issue.record("\(String(describing: core.receiverStatus.value))")
                return
            }
            #expect(count > 20)
            let start = device.simulation.clock.trueDate
            try device.advance(by: 60)
            #expect((25...30).contains(requests.count { $0 > start }), "Now it asks in one place only.")
        }
        #expect(device.network.violations == [])
    }

    @Test("adds the aircraft that no server knows, and the servers add what it does not know")
    func complementsServers() throws {
        let sky = device.network.sky.positions(around: .sanFrancisco, radius: 20, at: device.simulation.clock.trueDate)
        let (first, second) = (try #require(sky.first).aircraft, try #require(sky.last).aircraft)
        device.network.unreceivedAircraft = [
            .adsbLol: [first.address], .adsbFi: [first.address], .receiver: [second.address],
        ]
        let core = makeCore()
        try device.run(core) {
            try device.advance(by: 20)
            let now = core.environment.clock.now
            let tracks = core.tracks.value
            #expect(try #require(tracks[first.address]).isReceivedByUser(at: now))
            #expect(try #require(tracks[second.address]).isReceivedByUser(at: now) == false)
            let both = try #require(
                tracks.tracks.values.first { ![first.address, second.address].contains($0.address) }
            )
            #expect(both.isReceivedByUser(at: now))
            #expect(!both.type.isEmpty, "Only the servers know the types.")
        }
    }

    @Test("removes what has left its range after a minute, if nobody else knows it", arguments: [true, false])
    func removesLostAircraft(isOnline: Bool) throws {
        let sky = device.network.sky.positions(around: .sanFrancisco, radius: 20, at: device.simulation.clock.trueDate)
        let address = try #require(sky.first).aircraft.address
        device.network.unreceivedAircraft = [.adsbLol: [address], .adsbFi: [address]]
        if !isOnline { device.setPositionServers(.unreachable) }
        let core = makeCore()
        try device.run(core) {
            try device.advance(by: 20)
            #expect(core.tracks.value[address] != nil)
            device.network.unreceivedAircraft[.receiver] = [address]
            try device.advance(by: 60)
            #expect(core.tracks.value[address] != nil, "The antenna can miss it for a moment.")
            try device.advance(by: 20)
            #expect(core.tracks.value[address] == nil)
            #expect(core.tracks.value.tracks.count > 10)
        }
    }

    @Test("is enough while no server responds")
    func survivesOutage() throws {
        device.setPositionServers(.unreachable)
        let core = makeCore()
        try device.run(core) {
            try device.advance(by: 300)
            let scene = try #require(core.scene.value)
            #expect(core.environment.clock.now - scene.timestamp < 5)
            #expect(scene.flights.count > 5)
        }
    }

    @Test("is asked less and less often while it does not respond")
    func waitsAfterFailures() throws {
        let core = makeCore()
        try device.run(core) {
            try device.advance(by: 10)
            device.network[.receiver] = .unreachable
            try device.advance(by: 2)
            #expect(core.receiverStatus.value != .unreachable, "A single failure says little.")
            try device.advance(by: 100)
            #expect(core.receiverStatus.value == .unreachable)
            let start = device.simulation.clock.trueDate
            try device.advance(by: 300)
            // Every 30 seconds in five places.
            #expect(requests.count { $0 > start } <= 5 * 11)
            let end = device.simulation.clock.trueDate
            try device.advance(by: 1200)
            #expect(requests.count { $0 > end } <= 5 * 5, "The user is not at home.")

            device.network[.receiver] = .normal
            try device.simulation.run { await core.deviceDidConnect() }
            try device.advance(by: 1)
            #expect(core.receiverStatus.value != .unreachable)
        }
    }

    @Test(
        "does not count if its list is old or no list, and the user gets to know why",
        arguments: [
            (.outdated, .noList), (.maintenancePage, .noList), (.forbidden, .noList), (.unresponsive, .unreachable),
            (.unreachable, .unreachable),
        ] as [(SimulatedNetwork.Behavior, ReceiverStatus)]
    )
    func rejectsLists(behavior: SimulatedNetwork.Behavior, status: ReceiverStatus) throws {
        device.network[.receiver] = behavior
        let core = makeCore()
        try device.run(core) {
            try device.advance(by: 10)
            #expect(core.receiverStatus.value == status)
        }
    }

    @Test(
        "has a reason for not responding, of which the most helpful one counts",
        arguments: [
            ([], .invalidAddress), ([.timedOut, .cannotFindHost], .unreachable),
            ([.timedOut, .notConnectedToInternet], .noNetworkAccess),
            ([.appTransportSecurityRequiresSecureConnection, .timedOut], .insecureAddress),
        ] as [([URLError.Code], ReceiverStatus)]
    )
    func explainsFailure(codes: [URLError.Code], status: ReceiverStatus) {
        #expect(ReceiverStatus(codes.map { URLError($0) }) == status)
        if !codes.isEmpty { #expect(ReceiverStatus(codes.map { URLError($0) } + [FeedError.status(404)]) == .noList) }
    }

    @Test("is asked less often while the device saves energy")
    func savesEnergy() throws {
        let core = makeCore()
        core.setDataUsage(.reduced)
        try device.run(core) {
            try device.advance(by: 10)
            let start = device.simulation.clock.trueDate
            try device.advance(by: 60)
            #expect((10...20).contains(requests.count { $0 > start }))
        }
    }

    @Test("is only asked when the user has finished typing, and not any more after they have removed the address")
    func followsAddress() throws {
        let core = makeCore(receiver: "")
        func type(_ text: String) {
            var settings = CoreSettings()
            settings.receiverAddress = text
            core.setSettings(settings)
        }
        try device.run(core) {
            try device.advance(by: 5)
            #expect(core.receiverStatus.value == nil)
            let address = "raspberrypi.local"
            for count in 1...address.count {
                type(String(address.prefix(count)))
                try device.advance(by: 0.3)
            }
            #expect(requests.isEmpty)
            #expect(core.receiverStatus.value == .connecting)
            try device.advance(by: 2)
            #expect(!requests.isEmpty)
            #expect(core.receiverStatus.value != .connecting)

            type("")
            try device.advance(by: 1)
            #expect(core.receiverStatus.value == nil)
            let count = requests.count
            try device.advance(by: 60)
            #expect(requests.count == count)
        }
        #expect(device.network.violations == [], "No other device was asked.")
    }

    @Test("can be an address that makes no sense")
    func ignoresNonsense() throws {
        let core = makeCore(receiver: "http://")
        try device.run(core) {
            try device.advance(by: 10)
            #expect(core.receiverStatus.value == .invalidAddress)
        }
        #expect(requests.isEmpty)
    }
}
