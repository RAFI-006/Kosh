import Foundation

/// Plain-language dates for lists: "Today", "Yesterday", "Mon, 30 Nov".
/// `now` and `calendar` are passed in so tests don't depend on the clock.
enum KoshDateText {
    /// Section header for a day of history.
    static func day(_ date: Date, now: Date, calendar: Calendar) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "Today" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) {
            return "Yesterday"
        }
        var style = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone)
            .weekday(.abbreviated).day().month(.abbreviated)
        if !calendar.isDate(date, equalTo: now, toGranularity: .year) {
            style = style.year()
        }
        return date.formatted(style)
    }

    /// Time of day, e.g. "2:15 PM", for rows under a day header.
    static func time(_ date: Date, calendar: Calendar) -> String {
        date.formatted(Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).hour().minute())
    }

    /// Day and time in one, e.g. "Today, 2:15 PM", for rows with no header.
    static func dayAndTime(_ date: Date, now: Date, calendar: Calendar) -> String {
        "\(day(date, now: now, calendar: calendar)), \(time(date, calendar: calendar))"
    }
}
