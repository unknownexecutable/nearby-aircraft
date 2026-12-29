/// Something that is displayed with a countdown.
protocol CountdownEvent {
    var time: Timestamp { get }
    /// Whether another prediction is about the same event, even if the time is different.
    func isSameEvent(as other: Self) -> Bool
}

extension Array where Element: CountdownEvent {
    /// Keeps earlier predictions as long as the new ones confirm them within 3 seconds.
    ///
    /// Every scan changes the predicted times a little. Without this, a countdown would jump back and forth.
    func stabilized(by previous: [Element]) -> [Element] {
        map { new in previous.first { $0.isSameEvent(as: new) && abs($0.time - new.time) < 3 } ?? new }
    }
}
