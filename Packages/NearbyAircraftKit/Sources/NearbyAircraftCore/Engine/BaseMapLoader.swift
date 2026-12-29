/// Loads the base map around the user, one part after the other.
actor BaseMapLoader {
    /// Is published again for every part that has been loaded.
    nonisolated let baseMap = AsyncCurrentValue<BaseMap?>(nil)
    private let source: BaseMapSource

    init(_ source: BaseMapSource) { self.source = source }

    /// Loads the parts that are missing. A part that cannot be loaded now is loaded by the next call.
    ///
    /// - Parameter currentArea: Is asked before and after every request, because the user may have moved, or may not allow their
    ///   location to be used any more.
    func load(for area: CoverageArea, _ currentArea: () -> CoverageArea?) async {
        var map = BaseMapSource.emptyMap(for: area)
        func isNeeded() -> Bool { currentArea().map { BaseMapSource.emptyMap(for: $0).isSameArea(as: map) } ?? false }

        if let shown = baseMap.value, shown.isSameArea(as: map) { map = shown }
        publish(map)
        for part in map.missingParts where isNeeded() {
            guard let loaded = try? await source.load(part, of: map, priority: .routine), isNeeded() else { continue }
            map = loaded
            publish(map)
        }
    }

    private func publish(_ map: BaseMap) {
        // While the user travels, the roads would disappear for some seconds every few miles.
        if let shown = baseMap.value, shown.bounds.contains(map.center),
            shown.missingParts.count < map.missingParts.count
        {
            return
        }
        baseMap.sendIfChanged(map)
    }

    func clear() { baseMap.send(nil) }
}
