import Foundation
import NearbyAircraftCore

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The servers that the engine uses, with the problems that real ones have.
///
/// Whatever a real server would object to is recorded in ``violations``. No test may cause one.
package final class SimulatedNetwork: HTTPTransport {
    package enum Server: String, Sendable, CaseIterable {
        case adsbLol = "api.adsb.lol"
        case adsbFi = "opendata.adsb.fi"
        case routes = "vrs-standing-data.adsb.lol"
        case orbits = "celestrak.org"
        case weather = "aviationweather.gov"
        case baseMaps = "postpass.geofabrik.de"
        /// The receiver of the user, in San Francisco.
        case receiver = "raspberrypi.local"
    }

    package enum Behavior: Sendable, CaseIterable {
        case normal
        /// Responds after up to 5 seconds.
        case slow
        case unresponsive
        case unreachable
        case forbidden
        case unavailable
        /// Responds with the status 503 and asks for a pause of a minute.
        case overloaded
        /// Responds with an HTML page and the status 200.
        case maintenancePage
        /// Responds with JSON that is not a list of aircraft.
        case unexpectedJSON
        /// Responds with lists in which many values are impossible.
        case corruptedValues
        /// Responds with lists that are 20 seconds old.
        case late
        /// Responds with the same old list again and again.
        case outdated
        case emptyLists
    }

    package struct Request: Sendable {
        package let server: Server
        package let url: URL
        package let date: Date
        /// `nil` unless it is a request for the traffic in an area.
        package let area: CoverageArea?
        /// Whether the device has received the data.
        package fileprivate(set) var isAnswered = false

        fileprivate init(_ url: URL, to server: Server, at date: Date) {
            self.server = server
            self.url = url
            self.date = date
            let path = url.pathComponents
            let numbers = path.compactMap { Double($0) }
            area =
                path.contains("point") || path.contains("lat")
                ? CoverageArea(
                    center: Coordinate(clampingLatitude: numbers[0], longitude: numbers[1]),
                    radius: numbers[2]
                ) : nil
        }
    }

    private struct State: Sendable {
        var behaviors: [Server: Behavior] = [:]
        var failureRate = 0.0
        var bandwidth = Double.infinity
        var transferCount = 0
        var unloadablePlaces: [Coordinate] = []
        var requests: [Request] = []
        /// When each server has asked to be left alone, and how often the user had set the clock until then.
        var pauses: [Server: (period: DateInterval, correctionCount: Int)] = [:]
        var violations: [String] = []
        var random: SeededGenerator
        var sky: SimulatedSky
        var unreceivedAircraft: [Server: Set<AircraftAddress>] = [:]
        var otherClientsRequestCount = 0
        var routes: [String: [String]] = [:]
        var airportsWithoutWeather: Set<String> = []
        var baseMap = Data(#"{"result":[{}]}"#.utf8)
        var receiverFolder = "/tar1090"
    }

    /// The number of requests per day that adsb.lol accepts.
    package static let dailyQuota = 500

    private let clock: any DeviceClock
    private let start: Date
    private let state: Locked<State>

    package init(_ clock: any DeviceClock, sky: SimulatedSky, seed: UInt64 = 1) {
        self.clock = clock
        start = (clock as? SimulatedClock)?.trueDate ?? clock.date
        state = Locked(State(random: SeededGenerator(seed: seed), sky: sky))
    }

    /// The time of the servers, whatever the device displays.
    private var date: Date { (clock as? SimulatedClock)?.trueDate ?? clock.date }
    /// How often the user has set the clock of the device.
    private var correctionCount: Int { (clock as? SimulatedClock)?.correctionCount ?? 0 }

    // MARK: Configuration

    package subscript(server: Server) -> Behavior {
        get { state.withLock { $0.behaviors[server] ?? .normal } }
        set { state.withLock { $0.behaviors[server] = newValue } }
    }

    /// The share of the requests that fail although the server works.
    package var failureRate: Double {
        get { state.withLock { $0.failureRate } }
        set { state.withLock { $0.failureRate = newValue } }
    }

    /// In bytes per second, for all responses together.
    package var bandwidth: Double {
        get { state.withLock { $0.bandwidth } }
        set { state.withLock { $0.bandwidth = newValue } }
    }

    /// No response about an area with one of these places ever arrives, as if the list was too long for the connection.
    package var unloadablePlaces: [Coordinate] {
        get { state.withLock { $0.unloadablePlaces } }
        set { state.withLock { $0.unloadablePlaces = newValue } }
    }

    package var sky: SimulatedSky {
        get { state.withLock { $0.sky } }
        set { state.withLock { $0.sky = newValue } }
    }

    /// The aircraft that no receiver of a server can see.
    package var unreceivedAircraft: [Server: Set<AircraftAddress>] {
        get { state.withLock { $0.unreceivedAircraft } }
        set { state.withLock { $0.unreceivedAircraft = newValue } }
    }

    /// The number of requests that others with the same network address have sent to adsb.lol today.
    package var otherClientsRequestCount: Int {
        get { state.withLock { $0.otherClientsRequestCount } }
        set { state.withLock { $0.otherClientsRequestCount = newValue } }
    }

    /// The IATA codes of the airports on the route of each callsign.
    package var routes: [String: [String]] {
        get { state.withLock { $0.routes } }
        set { state.withLock { $0.routes = newValue } }
    }

    /// The ICAO codes of airports without a weather station.
    package var airportsWithoutWeather: Set<String> {
        get { state.withLock { $0.airportsWithoutWeather } }
        set { state.withLock { $0.airportsWithoutWeather = newValue } }
    }

    package var baseMap: Data {
        get { state.withLock { $0.baseMap } }
        set { state.withLock { $0.baseMap = newValue } }
    }

    /// Where the receiver has its list. The app has to look for it.
    package var receiverFolder: String {
        get { state.withLock { $0.receiverFolder } }
        set { state.withLock { $0.receiverFolder = newValue } }
    }

    // MARK: Observation

    package var requests: [Request] { state.withLock { $0.requests } }

    /// Returns when the requests to a server were sent.
    package func requests(to server: Server) -> [Date] { requests.filter { $0.server == server }.map(\.date) }

    package func requestedURLs(since date: Date) -> [URL] { requests.filter { $0.date >= date }.map(\.url) }

    package var violations: [String] { state.withLock { $0.violations } }

    // MARK: Transport

    package func data(for urlRequest: URLRequest) async throws -> (Data, HTTPURLResponse) {
        guard let url = urlRequest.url, let server = url.host().flatMap(Server.init) else {
            state.withLock { $0.violations.append("Unknown server: \(urlRequest)") }
            throw URLError(.cannotFindHost)
        }
        let request = Request(url, to: server, at: date)
        let (index, isAccepted) = add(request)
        let behavior = behavior(for: request)
        if behavior == .unresponsive {
            try await clock.sleep(for: urlRequest.timeoutInterval)
            throw URLError(.timedOut)
        }
        try await clock.sleep(for: delay(of: behavior))
        if behavior == .unreachable { throw URLError(.cannotConnectToHost) }

        let (status, body) = isAccepted ? content(for: request, behavior) : (429, Data())
        try await transfer(body)
        let now = date
        var headers = ["Date": Self.httpDate(now)]
        if server == .adsbLol { headers["X-RateLimit-Remaining"] = String(max(0, remainingQuota)) }
        // The software for receivers has no limits, and never asks for a pause.
        if !isAccepted || behavior == .overloaded, server != .receiver {
            let pause = isAccepted ? 60 : 86_400 - Int(now.timeIntervalSince1970) % 86_400
            headers["Retry-After"] = String(pause)
            let period = DateInterval(start: now, duration: Double(pause))
            state.withLock { $0.pauses[server] = (period, correctionCount) }
        }
        guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: headers)
        else {
            throw URLError(.badServerResponse)
        }
        try Task.checkCancellation()
        state.withLock { $0.requests[index].isAnswered = status == 200 }
        return (body, response)
    }

    /// Waits until a response has arrived. All that arrive at the same time share the connection.
    private func transfer(_ body: Data) async throws {
        guard bandwidth < .infinity else { return }
        state.withLock { $0.transferCount += 1 }
        defer { state.withLock { $0.transferCount -= 1 } }
        // The servers compress their responses to about a sixth.
        var remainingBytes = Double(body.count) / 6
        while remainingBytes > 0 {
            let speed = state.withLock { $0.bandwidth / Double($0.transferCount) }
            let duration = min(0.1, remainingBytes / speed)
            try await clock.sleep(for: duration)
            remainingBytes -= speed * duration
        }
    }

    private static func httpDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .gmt
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        return formatter.string(from: date)
    }

    private var remainingQuota: Int {
        let day = Int(date.timeIntervalSince1970 / 86_400)
        return state.withLock { state in
            let ownCount = state.requests.count {
                $0.server == .adsbLol && Int($0.date.timeIntervalSince1970 / 86_400) == day
            }
            return Self.dailyQuota - ownCount - state.otherClientsRequestCount
        }
    }

    /// Returns the index of the request, and whether the limits of the server allow it.
    private func add(_ request: Request) -> (index: Int, isAccepted: Bool) {
        let (server, url, now) = (request.server, request.url, request.date)
        let index = state.withLock { state in
            let last = state.requests.last { $0.server == server }?.date ?? .distantPast
            state.requests.append(request)
            if !Self.isValid(url, server) { state.violations.append("Unknown request: \(url)") }
            if server == .adsbFi, now.timeIntervalSince(last) < 1 {
                state.violations.append("Two requests within a second: \(url)")
            }
            // A request can cross with the response that asks for the pause. After the user has set the clock, the app
            // cannot know when it ends.
            if let (period, correctionCount) = state.pauses[server], now > period.start + 0.1, now < period.end,
                correctionCount == self.correctionCount
            {
                state.violations.append("The server has asked for a pause: \(url)")
            }
            return state.requests.count - 1
        }
        guard server == .adsbLol, remainingQuota < 0 else { return (index, true) }
        // The app alone must never reach the quota. Together with others it can.
        if otherClientsRequestCount == 0 { state.withLock { $0.violations.append("The quota is exceeded: \(url)") } }
        return (index, false)
    }

    private func behavior(for request: Request) -> Behavior {
        state.withLock { state in
            if let area = request.area, state.unloadablePlaces.contains(where: area.contains) { return .unresponsive }
            if state.failureRate > 0, Double.random(in: 0...1, using: &state.random) < state.failureRate {
                return .unreachable
            }
            return state.behaviors[request.server] ?? .normal
        }
    }

    /// Whether the real server supports a request, and whether it only contains a rounded location.
    private static func isValid(_ url: URL, _ server: Server) -> Bool {
        let text = String(url.absoluteString.dropFirst("https://".count + server.rawValue.count))
        return switch server {
        case .adsbLol:
            text.wholeMatch(of: /\/v2\/point\/-?\d+\.\d\d\/-?\d+\.\d\d\/\d{1,3}/) != nil
                || text.wholeMatch(of: /\/v2\/(callsign|reg)\/[A-Z0-9-]{1,8}(,[A-Z0-9-]{1,8})*/) != nil
                || text.wholeMatch(of: /\/v2\/(hex|sqk)\/[0-9a-f]{4,6}/) != nil
        case .adsbFi:
            text.wholeMatch(of: /\/api\/v3\/lat\/-?\d+\.\d\d\/lon\/-?\d+\.\d\d\/dist\/\d{1,3}/) != nil
                || text.wholeMatch(of: /\/api\/v2\/(callsign|registration|hex|sqk)\/[A-Za-z0-9_-]{1,8}/) != nil
                || text == "/api/v2/mil"
        case .routes: text.wholeMatch(of: /\/routes\/([A-Z0-9]{2})\/\1[A-Z0-9]{1,6}\.json/) != nil
        case .orbits: text == "/NORAD/elements/gp.php?CATNR=25544&FORMAT=json"
        case .weather:
            text.wholeMatch(of: /\/api\/data\/metar\?format=json&ids=[A-Z0-9]{4}/) != nil
                || text.hasPrefix("/api/data/metar?format=json&bbox=") && isBox(url.queryItem("bbox") ?? "")
        case .baseMaps: text.hasPrefix("/api/interpreter?options%5Bgeojson%5D=false&data=WITH%20area%20AS")
        case .receiver: url.path().hasSuffix("/data/aircraft.json")
        }
    }

    /// Whether the text consists of a southwestern and a northeastern corner, such as `37.1,-123.3,38.5,-121.5`.
    private static func isBox(_ text: String) -> Bool {
        let numbers = text.split(separator: ",").compactMap { Double($0) }
        return numbers.count == 4 && numbers[0] < numbers[2] && numbers[1] < numbers[3]
    }

    private func delay(of behavior: Behavior) -> Seconds {
        state.withLock { state in
            switch behavior {
            case .slow: Double.random(in: 1...5, using: &state.random)
            default: Double.random(in: 0.05...0.5, using: &state.random)
            }
        }
    }

    // MARK: Responses

    private func content(for request: Request, _ behavior: Behavior) -> (status: Int, body: Data) {
        let url = request.url
        switch behavior {
        case .forbidden: return (403, Data())
        case .unavailable, .overloaded: return (503, Data())
        case .maintenancePage: return (200, Data("<!doctype html><html><body>Down for maintenance</body></html>".utf8))
        case .unexpectedJSON: return (200, state.withLock { Self.unexpectedJSON(&$0.random) })
        default: break
        }
        switch request.server {
        case .adsbLol, .adsbFi: return (200, aircraftList(for: request, behavior))
        case .receiver:
            let isRightPlace = url.port == nil && url.path() == receiverFolder + "/data/aircraft.json"
            return isRightPlace ? (200, receivedAircraft(behavior)) : (404, Data())
        case .orbits: return (200, Self.spaceStationOrbit(at: date))
        case .weather:
            if airportsWithoutWeather.contains(where: { url.absoluteString.hasSuffix("ids=\($0)") }) {
                return (204, Data())
            }
            return (200, state.withLock { Self.weather(for: url, at: date, &$0.random) })
        case .baseMaps: return (200, baseMap)
        case .routes:
            let callsign = url.deletingPathExtension().lastPathComponent
            return routes[callsign].map { (200, Self.route(of: callsign, airports: $0)) } ?? (404, Data())
        }
    }

    /// The positions are a little older than the response.
    private func listDate(_ behavior: Behavior) -> Date {
        switch behavior {
        case .outdated: start - 600
        case .late: date - 20
        default: date - 0.2
        }
    }

    /// What the software of a receiver writes every second. It does not know the types and registrations.
    private func receivedAircraft(_ behavior: Behavior) -> Data {
        let date = listDate(behavior)
        let positions = behavior == .emptyLists ? [] : sky.positions(around: .sanFrancisco, radius: 120, at: date)
        let unreceived = unreceivedAircraft[.receiver] ?? []
        var entries = positions.filter { !unreceived.contains($0.aircraft.address) }.map { $0.readsbEntry() }
        for index in entries.indices {
            for key in ["r", "t", "desc", "ownOp", "year", "dbFlags"] { entries[index][key] = nil }
        }
        if behavior == .corruptedValues {
            entries = state.withLock { state in entries.map { Self.corrupted($0, &state.random) } }
        }
        let list = JSON.array(entries.map(JSON.object))
        return JSON.object(["now": .number(date.timeIntervalSince1970), "messages": 1_234_567, "aircraft": list]).data
    }

    private func aircraftList(for request: Request, _ behavior: Behavior) -> Data {
        let date = listDate(behavior)
        let name = request.url.lastPathComponent
        let names = name.split(separator: ",").map(String.init)
        let positions: [SimulatedSky.Position]
        if behavior == .emptyLists {
            positions = []
        } else if let area = request.area {
            positions = sky.positions(around: area.center, radius: area.radius, at: date)
        } else {
            positions = sky.positions(at: date).filter { position in
                let aircraft = position.aircraft
                return name == "mil"
                    ? aircraft.isMilitary
                    : names.contains(aircraft.callsign.string) || names.contains(aircraft.registration.string)
                        || aircraft.address.digits == name || aircraft.squawk.description == name
            }
        }
        let unreceived = unreceivedAircraft[request.server] ?? []
        var entries = positions.filter { !unreceived.contains($0.aircraft.address) }.map { $0.readsbEntry() }
        if let area = request.area, behavior != .emptyLists { entries += Self.otherEntries(in: area) }
        if behavior == .corruptedValues {
            entries = state.withLock { state in entries.map { Self.corrupted($0, &state.random) } }
        }
        var list = entries.map(JSON.object)
        if behavior == .corruptedValues { list += [5, "x", [], [:], .null] }
        let time = (date.timeIntervalSince1970 * 1000).rounded()
        return JSON.object(["ac": .array(list), "now": .number(time), "msg": "No error"]).data
    }

    /// Real lists also contain vehicles on airports, and aircraft whose position is unknown.
    private static func otherEntries(in area: CoverageArea) -> [[String: JSON]] {
        let vehicle: [String: JSON] = [
            "hex": "adf001", "type": "adsb_icao_nt", "flight": "OPS21   ", "category": "C2", "alt_baro": "ground",
            "gs": 12, "lat": .number(area.center.latitude), "lon": .number(area.center.longitude), "seen_pos": 1.2,
        ]
        return [
            vehicle, ["hex": "adf002", "type": "mode_s", "flight": "N12345  ", "category": "A1", "alt_baro": 3500],
        ]
    }

    private static func corrupted(_ entry: [String: JSON], _ random: inout SeededGenerator) -> [String: JSON] {
        let values: [JSON] = [.null, "x", "", -1e9, 1e12, [:], [1, 2], true, "\u{0}\u{1F680}", -0.5]
        var entry = entry
        for key in entry.keys.sorted() where key != "hex" && Double.random(in: 0...1, using: &random) < 0.1 {
            entry[key] = values.randomElement(using: &random)
        }
        return entry
    }

    private static func unexpectedJSON(_ random: inout SeededGenerator) -> Data {
        let texts = [
            "null", "[]", "{}", "5", #"{"ac":null}"#, #"{"ac":{}}"#, #"{"ac":"x"}"#, #"{"ac":[null,5,"x",[],{}]}"#, "",
            "{",
        ]
        return Data((texts.randomElement(using: &random) ?? "").utf8)
    }

    /// The orbit of the International Space Station in the format of CelesTrak, determined six hours ago.
    private static func spaceStationOrbit(at date: Date) -> Data {
        let epoch = date - 21_600
        // The elements of a real orbit, moved forward to the simulated time.
        let days = (epoch.timeIntervalSince1970 - 1_798_300_000) / 86_400
        let time = epoch.formatted(
            Date.ISO8601FormatStyle().year().month().day().time(includingFractionalSeconds: true)
        )
        let orbit: JSON = [
            "OBJECT_NAME": "ISS (ZARYA)", "EPOCH": .string(time), "MEAN_MOTION": 15.50007816,
            "ECCENTRICITY": 0.00065658, "INCLINATION": 51.6322,
            "RA_OF_ASC_NODE": .number(compassDegrees(67.3895 - 5 * days)), "ARG_OF_PERICENTER": 170.3643,
            "MEAN_ANOMALY": .number(compassDegrees(189.7473 + 15.50007816 * 360 * days)),
            "MEAN_MOTION_DOT": 0.00005637, "BSTAR": 0.00010663696,
        ]
        return JSON.array([orbit]).data
    }

    /// Weather reports in the format of the Aviation Weather Center, for a single airport or an area.
    private static func weather(for url: URL, at date: Date, _ random: inout SeededGenerator) -> Data {
        let time = JSON.number((date.timeIntervalSince1970 - 900).rounded())
        if let airport = url.queryItem("ids") {
            let report: JSON = [
                "icaoId": .string(airport), "obsTime": time, "temp": 14.4, "dewp": 9.4, "wdir": 290, "wspd": 17,
                "wgst": 24, "visib": "10+", "altim": 1016.3,
                "rawOb": .string("METAR \(airport) 262056Z 29017G24KT 10SM SCT012 BKN025 14/09 A3001"),
                "clouds": [["cover": "SCT", "base": 1200], ["cover": "BKN", "base": 2500]],
            ]
            return JSON.array([report]).data
        }
        let box = (url.queryItem("bbox") ?? "").split(separator: ",").compactMap { Double($0) }
        guard box.count == 4 else { return JSON.array([]).data }
        let reports = (0..<4).map { index -> JSON in
            let base = 100 * Double(Int.random(in: 5...200, using: &random))
            return [
                "icaoId": .string("K00\(index)"), "obsTime": time, "elev": 100,
                "lat": .number(.random(in: box[0]...box[2], using: &random)),
                "lon": .number(.random(in: box[1]...box[3], using: &random)),
                "clouds": [["cover": index == 0 ? "OVC" : "SCT", "base": .number(base)]],
            ]
        }
        return JSON.array(reports).data
    }

    private static let airports:
        [String: (icao: String, city: String, country: String, latitude: Double, longitude: Double)] = [
            "SFO": ("KSFO", "San Francisco", "US", 37.619, -122.375),
            "LAX": ("KLAX", "Los Angeles", "US", 33.943, -118.408),
            "DEN": ("KDEN", "Denver", "US", 39.862, -104.673), "SEA": ("KSEA", "Seattle", "US", 47.449, -122.309),
            "JFK": ("KJFK", "New York", "US", 40.64, -73.779), "LHR": ("EGLL", "London", "GB", 51.471, -0.462),
        ]

    /// A route in the format of the Virtual Radar Server standing data.
    private static func route(of callsign: String, airports codes: [String]) -> Data {
        let stops = codes.compactMap { code in
            airports[code].map { airport -> JSON in
                [
                    "name": .string(airport.city + " International Airport"), "icao": .string(airport.icao),
                    "iata": .string(code), "location": .string(airport.city), "countryiso2": .string(airport.country),
                    "lat": .number(airport.latitude), "lon": .number(airport.longitude),
                ]
            }
        }
        let codes = JSON.string(codes.joined(separator: "-"))
        return JSON.object(["callsign": .string(callsign), "airport_codes": codes, "_airports": .array(stops)]).data
    }
}

extension URL {
    fileprivate func queryItem(_ name: String) -> String? {
        URLComponents(url: self, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == name }?.value
    }
}
