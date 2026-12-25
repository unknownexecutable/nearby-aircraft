import CoreLocation
import Foundation
import JavaScriptCore

/// What the person set for one widget.
struct Choice: Hashable {
    var radius = "25 nm"
    var ground = false
    var key: String { "state " + radius + (ground ? " ground" : "") }
}

/// Files that the app and its widgets share.
enum Store {
    static let group = "group.com.unknownexecutable.nearbyaircraft"
    private static let folder: URL = {
        let files = FileManager.default
        let base = files.containerURL(forSecurityApplicationGroupIdentifier: group) ?? files.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let folder = base.appendingPathComponent("radar", isDirectory: true)
        try? files.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }()
    private static func file(_ key: String) -> URL {
        folder.appendingPathComponent(Data(key.utf8).base64EncodedString().replacingOccurrences(of: "/", with: "_"))
    }
    static func read(_ key: String) -> String? { try? String(contentsOf: file(key), encoding: .utf8) }
    static func write(_ key: String, _ text: String) { try? Data(text.utf8).write(to: file(key), options: .atomic) }
    static func drop(_ key: String) { try? FileManager.default.removeItem(at: file(key)) }
}

/// Where the iPhone is, to about 1 km. Falls back to the last place, however old.
@MainActor
final class Finder: NSObject, CLLocationManagerDelegate {
    static let shared = Finder()
    let manager = CLLocationManager()
    private var waiting: [CheckedContinuation<[Double]?, Never>] = []

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    var isAllowed: Bool { manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .authorizedAlways }
    private var kept: [Double]? {
        let parts = (Store.read("place") ?? "").split(separator: " ").compactMap { Double($0) }
        return parts.count == 3 ? parts : nil
    }

    func current() async -> [Double]? {
        guard isAllowed else { return kept }
        if let now = manager.location, -now.timestamp.timeIntervalSinceNow < 120 { return keep(now) }
        return await withCheckedContinuation { next in
            waiting.append(next)
            manager.requestLocation()
            Task { try? await Task.sleep(nanoseconds: 8_000_000_000); self.finish(self.kept) }
        }
    }

    private func keep(_ place: CLLocation) -> [Double] {
        let spot = [place.coordinate.latitude, place.coordinate.longitude, place.horizontalAccuracy]
        Store.write("place", spot.map { String($0) }.joined(separator: " "))
        return spot
    }
    private func finish(_ spot: [Double]?) {
        let all = waiting
        waiting = []
        all.forEach { $0.resume(returning: spot) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations places: [CLLocation]) {
        guard let place = places.last else { return }
        Task { @MainActor in self.finish(self.keep(place)) }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.finish(self.kept) }
    }
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in NotificationCenter.default.post(name: .placeChanged, object: nil) }
    }
}

extension Notification.Name {
    static let placeChanged = Notification.Name("placeChanged")
}

/// Runs widget.js, the same file that the Claude widget runs, inside host.js.
final class Engine: @unchecked Sendable {
    static let shared = Engine()
    private let queue = DispatchQueue(label: "radar.engine")
    private var made: JSContext?
    private var ends: [Int: (String, String) -> Void] = [:]
    private var count = 0

    // MARK: what the app asks for

    /// Asks for new aircraft. Gives back what went wrong, or nil.
    func refresh(_ choice: Choice, isTap: Bool) async -> String? {
        await withCheckedContinuation { next in
            queue.async {
                guard let js = self.context() else { return next.resume(returning: "The radar did not start") }
                self.count += 1
                self.ends[self.count] = { state, trouble in
                    if trouble.isEmpty { Store.write(choice.key, state) }
                    next.resume(returning: trouble.isEmpty ? nil : trouble)
                }
                let job = self.job(choice, family: "medium", size: CGSize(width: 342, height: 162), state: Store.read(choice.key), now: Date())
                js.objectForKeyedSubscript("load")?.call(withArguments: [self.count, job, isTap])
            }
        }
    }

    /// The pictures of the next minutes, from what is known.
    func frames(_ choice: Choice, family: String, size: CGSize, sample: String? = nil, now: Date = Date()) async -> [Frame] {
        await withCheckedContinuation { next in
            queue.async {
                autoreleasepool {
                    guard let js = self.context() else { return next.resume(returning: []) }
                    let job = self.job(choice, family: family, size: size, state: sample ?? Store.read(choice.key), now: now)
                    guard let text = js.objectForKeyedSubscript("pictures")?.call(withArguments: [job])?.toString(),
                          let list = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [[String: Any]] else { return next.resume(returning: []) }
                    let drawings = (0 ..< Int(js.objectForKeyedSubscript("drawingCount")?.call(withArguments: [])?.toInt32() ?? 0)).map { self.drawing($0, js) }
                    next.resume(returning: list.compactMap { one in
                        guard let at = one["at"] as? NSNumber, let tree = one["tree"] as? [String: Any] else { return nil }
                        return Frame(date: Date(timeIntervalSince1970: at.doubleValue / 1000), root: Piece(tree, key: "root", drawings: drawings))
                    })
                }
            }
        }
    }

    // MARK: the script

    private func job(_ choice: Choice, family: String, size: CGSize, state: String?, now: Date) -> String {
        let saved = state.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) } ?? [String: Any]()
        let hours = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .current)?.contains("a") == true ? 12 : 24
        let all: [String: Any] = [
            "now": (now.timeIntervalSince1970 * 1000).rounded(), "family": family, "width": size.width, "height": size.height,
            "locale": Locale.current.identifier(.bcp47), "timeZone": TimeZone.current.identifier, "largeText": false,
            "units": ["hours": hours, "system": "us", "temperature": "fahrenheit"] as [String: Any],
            "settings": ["option": choice.radius, "enabled": choice.ground] as [String: Any], "state": saved,
        ]
        return (try? JSONSerialization.data(withJSONObject: all)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
    }

    private func drawing(_ index: Int, _ js: JSContext) -> Drawing {
        guard let value = js.objectForKeyedSubscript("drawingNumbers")?.call(withArguments: [index]), let ref = js.jsGlobalContextRef,
              let object = JSValueToObject(ref, value.jsValueRef, nil), let bytes = JSObjectGetTypedArrayBytesPtr(ref, object, nil) else { return Drawing(numbers: [], paints: []) }
        let length = JSObjectGetTypedArrayLength(ref, object, nil)
        let numbers = Array(UnsafeBufferPointer(start: bytes.assumingMemoryBound(to: Float.self), count: length))
        let text = js.objectForKeyedSubscript("drawingPaints")?.call(withArguments: [index])?.toString() ?? "[]"
        let paints = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [Any] ?? []
        return Drawing(numbers: numbers, paints: paints.map(Paint.init))
    }

    private func answer(_ id: Int, _ value: Any?, _ trouble: String = "") {
        queue.async { self.made?.objectForKeyedSubscript("answer")?.call(withArguments: [id, value ?? NSNull(), trouble]) }
    }

    private func context() -> JSContext? {
        if let made { return made }
        func code(_ name: String) -> String? { Bundle.main.url(forResource: name, withExtension: "js").flatMap { try? String(contentsOf: $0, encoding: .utf8) } }
        guard let js = JSContext(), let host = code("host"), let widget = code("widget") else { return nil }
        js.exceptionHandler = { _, trouble in print("radar:", trouble?.toString() ?? "unknown") }
        let sleep: @convention(block) (Int, Double) -> Void = { id, ms in
            DispatchQueue.global().asyncAfter(deadline: .now() + ms / 1000) { self.answer(id, 0) }
        }
        let place: @convention(block) (Int) -> Void = { id in
            Task { @MainActor in
                let spot = await Finder.shared.current()
                self.answer(id, spot, spot == nil ? "No place yet" : "")
            }
        }
        let fetch: @convention(block) (Int, String) -> Void = { id, address in
            let plain = address.replacingOccurrences(of: "[", with: "%5B").replacingOccurrences(of: "]", with: "%5D")
            guard let url = URL(string: plain) else { return self.answer(id, nil, "Not an address") }
            var request = URLRequest(url: url, timeoutInterval: 10)
            request.setValue("NearbyAircraft (iPhone widget)", forHTTPHeaderField: "User-Agent")
            URLSession.shared.dataTask(with: request) { data, response, trouble in
                guard let data, let status = (response as? HTTPURLResponse)?.statusCode else { return self.answer(id, nil, trouble?.localizedDescription ?? "No connection") }
                self.answer(id, ["status": status, "body": String(decoding: data, as: UTF8.self)] as [String: Any])
            }.resume()
        }
        let read: @convention(block) (String) -> String? = { Store.read($0) }
        let write: @convention(block) (String, String) -> Void = { Store.write($0, $1) }
        let drop: @convention(block) (String) -> Void = { Store.drop($0) }
        let log: @convention(block) (String) -> Void = { print("radar:", $0) }
        let done: @convention(block) (Int, String, String) -> Void = { id, state, trouble in self.ends.removeValue(forKey: id)?(state, trouble) }
        let blocks: [(String, AnyObject)] = [
            ("__sleep", unsafeBitCast(sleep, to: AnyObject.self)), ("__place", unsafeBitCast(place, to: AnyObject.self)), ("__fetch", unsafeBitCast(fetch, to: AnyObject.self)),
            ("__read", unsafeBitCast(read, to: AnyObject.self)), ("__write", unsafeBitCast(write, to: AnyObject.self)), ("__drop", unsafeBitCast(drop, to: AnyObject.self)),
            ("__log", unsafeBitCast(log, to: AnyObject.self)), ("__done", unsafeBitCast(done, to: AnyObject.self)),
        ]
        for (name, block) in blocks { js.setObject(block, forKeyedSubscript: name as NSString) }
        js.evaluateScript(host)
        js.evaluateScript("(function () {\n" + widget + "\n})();")
        made = js
        return js
    }
}
