import Foundation

/// A real sky over San Francisco, for the widget gallery and before the first look.
struct Sample {
    let state: String
    let now: Date

    static func load() -> Sample? {
        guard let url = Bundle.main.url(forResource: "sample", withExtension: "json"), let data = try? Data(contentsOf: url),
              let all = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let state = all["state"] as? [String: Any], let at = state["at"] as? NSNumber,
              let files = all["files"] as? [String: String], let text = try? JSONSerialization.data(withJSONObject: state) else { return nil }
        for (key, value) in files where Store.read(key) == nil { Store.write(key, value) }
        return Sample(state: String(decoding: text, as: UTF8.self), now: Date(timeIntervalSince1970: at.doubleValue / 1000 + 14))
    }
}
