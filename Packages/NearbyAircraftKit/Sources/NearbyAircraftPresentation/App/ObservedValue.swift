import NearbyAircraftCore
import Observation

/// Makes a value of the engine observable for SwiftUI.
@MainActor @Observable
public final class ObservedValue<Value: Sendable> {
    public private(set) var value: Value
    @ObservationIgnored private var task: Task<Void, Never>?

    init(_ source: AsyncCurrentValue<Value>, _ environment: CoreEnvironment) {
        value = source.value
        task = environment.startMainTask { [weak self] in
            for await value in source.values { self?.value = value }
        }
    }

    deinit { task?.cancel() }
}

extension CoreEnvironment {
    /// Starts a task on the main actor. In a simulation, everything that it calls is simulated, too.
    @MainActor @discardableResult
    func startMainTask(_ operation: @escaping @MainActor () async -> Void) -> Task<Void, Never> {
        Task(executorPreference: executor) { await operation() }
    }
}
