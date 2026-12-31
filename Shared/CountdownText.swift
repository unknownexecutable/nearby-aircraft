import SwiftUI

/// The time until a moment, and afterwards the time of day at which it was.
struct CountdownText: View {
    let date: Date
    /// Whether nothing updates the view any more. A countdown would stay at zero, so it shows the time of day from now on.
    var isStale = false

    var body: some View {
        if date > .now, !isStale {
            Text(timerInterval: Date.now...date, countsDown: true).monospacedDigit()
        } else {
            Text(date, format: .dateTime.hour().minute())
        }
    }
}
