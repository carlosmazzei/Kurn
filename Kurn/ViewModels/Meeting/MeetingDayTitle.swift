import Foundation

/// The header over one day of meetings: "Today" and "Yesterday" with the date under them, the date alone otherwise.
struct MeetingDayTitle: Equatable {
    let title: String
    let subtitle: String?

    init(day: Date, now: Date = Date(), calendar: Calendar = .current) {
        // The year only when it is not this one.
        let style = Date.FormatStyle.dateTime.weekday(.wide).month(.wide).day()
        let date = day.formatted(calendar.isDate(day, equalTo: now, toGranularity: .year) ? style : style.year())
        let yesterday = calendar.date(byAdding: .day, value: -1, to: now)
        if calendar.isDate(day, inSameDayAs: now) {
            title = NSLocalizedString("meetings.day.today", comment: "Today")
            subtitle = date
        } else if let yesterday, calendar.isDate(day, inSameDayAs: yesterday) {
            title = NSLocalizedString("meetings.day.yesterday", comment: "Yesterday")
            subtitle = date
        } else {
            title = date
            subtitle = nil
        }
    }
}
