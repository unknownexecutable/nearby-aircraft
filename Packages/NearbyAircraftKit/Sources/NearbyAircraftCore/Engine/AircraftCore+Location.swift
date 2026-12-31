extension AircraftCore {
    private static let lastLocationKey = "lastLocation"

    /// Uses the last known location if the device needs too long to determine the current one.
    func observeLocation() async {
        while !Task.isCancelled {
            let inputs = inputs.revision
            var timeout: Seconds = 3600
            if inputs.value.location == .unknown {
                await self.inputs.waitForChange(after: inputs.number, timeout: 8, environment.clock)
                await useLastKnownLocation()
            } else if await !saveOrForgetLocation() {
                // The database can be unavailable for a moment.
                timeout = 30
            }
            await self.inputs.waitForChange(after: inputs.number, timeout: timeout, environment.clock)
        }
    }

    func useLastKnownLocation() async {
        guard let last = await lastKnownLocation() else { return }
        updateInputs { if $0.location == .unknown { $0.location = .known(last) } }
    }

    /// Returns the location of the last session, rounded to about half a mile.
    package func lastKnownLocation() async -> Coordinate? {
        do {
            return try await cache.read { try $0.value(Coordinate.self, for: Self.lastLocationKey) }
        } catch {
            environment.logError("The last location cannot be read: \(error)")
            return nil
        }
    }

    /// Stores the location for the next launch, or deletes everything that reveals it if the user does not allow it any more.
    ///
    /// - Returns: Whether the databases were available.
    @discardableResult
    func saveOrForgetLocation() async -> Bool {
        if location == .denied, observedLocation == nil {
            scene.send(nil)
            await baseMapLoader.clear()
        }
        do {
            let stored = try await cache.read { try $0.value(Coordinate.self, for: Self.lastLocationKey) }
            switch location {
            case .unknown: break
            case .known(let coordinate):
                let coarse = CoarseCoordinate(coordinate).coordinate
                if coarse != stored { try await cache.write { try $0.setValue(coarse, for: Self.lastLocationKey) } }
            case .denied:
                guard stored != nil || inputs.value.hasUsedLocation else { break }
                // Without a stored location, the recording only shows places that the user has chosen.
                if stored != nil {
                    try await eraseRecording()
                    try await dailyTargets.deleteStatistics()
                }
                try await cache.write { connection in
                    // The URLs contain the rounded location.
                    try connection.deleteResponses()
                    try connection.setValue(nil as Coordinate?, for: Self.lastLocationKey)
                }
                inputs.update { $0.locationWasDeleted() }
            }
            return true
        } catch {
            environment.logError("The stored location cannot be updated: \(error)")
            return false
        }
    }
}

package enum LocationError: Error, Sendable {
    case unknown
    case denied
}
