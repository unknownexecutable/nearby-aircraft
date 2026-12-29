import SwiftUI

/// The time until a moment, and afterwards the time of day at which it was.
struct CountdownText: View {
    let date: Date

    var body: some View {
        if date > .now {
            Text(timerInterval: Date.now...date, countsDown: true).monospacedDigit()
        } else {
            Text(date, format: .dateTime.hour().minute())
        }
    }
}
