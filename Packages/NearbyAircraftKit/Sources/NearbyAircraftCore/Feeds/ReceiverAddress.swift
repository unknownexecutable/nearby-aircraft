import Foundation

/// Where the receiver of the user can have its list of aircraft.
struct ReceiverAddress {
    /// The places that the common software uses. Empty if the text is not an address.
    let listURLs: [URL]

    /// - Parameter text: A device in the network, such as `raspberrypi.local` or `192.168.1.20:8080`, or the page that the user
    ///   opens in a browser, such as `http://raspberrypi.local/tar1090/?icao=a12345`.
    init(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespaces)
        guard var address = URLComponents(string: text.contains("://") ? text : "http://" + text),
            ["http", "https"].contains(address.scheme), !(address.host ?? "").isEmpty
        else {
            listURLs = []
            return
        }
        (address.query, address.fragment) = (nil, nil)
        if address.path.hasSuffix(".json") {
            listURLs = [address.url].compactMap(\.self)
            return
        }
        func listURL(in folder: String, port: Int? = nil) -> URL? {
            var list = address
            list.port = port ?? address.port
            list.path = folder + "/data/aircraft.json"
            return list.url
        }
        let folder = address.path.split(separator: "/").filter { !$0.contains(".") }.map { "/" + $0 }.joined()
        guard folder.isEmpty else {
            listURLs = [listURL(in: folder)].compactMap(\.self)
            return
        }
        // Those of readsb and of both versions of PiAware. Container images have the list at the top, often on a port of its own.
        var urls = ["/tar1090", "/skyaware", "/dump1090-fa", ""].map { listURL(in: $0) }
        if address.port == nil { urls.append(listURL(in: "", port: 8080)) }
        listURLs = urls.compactMap(\.self)
    }
}
