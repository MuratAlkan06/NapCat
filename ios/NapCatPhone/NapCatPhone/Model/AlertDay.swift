import SwiftUI

/// The alerts of one calendar day, in the list's own order (newest first),
/// under the day's name.
struct AlertDay: Identifiable, Equatable {
    /// The day's first moment.
    let id: Date
    /// "Today", "Yesterday", or the date.
    let name: String
    /// The name as the heading over the day draws it: a date's day stays on
    /// its month's line.
    let heading: String
    let isToday: Bool
    let alerts: [PhoneAlert]

    /// The alerts by the days of `calendar`, in its time zone, as they are at
    /// `now`. A Mac's clock may run a little ahead: an alert from later than
    /// `now` came now, so no day lies in the future.
    static func days(_ alerts: [PhoneAlert], now: Date, calendar: Calendar, locale: Locale = .current) -> [AlertDay] {
        var order: [Date] = []
        var byDay: [Date: [PhoneAlert]] = [:]
        for alert in alerts {
            let day: Date = calendar.startOfDay(for: min(alert.firedAt, now))
            if byDay[day] == nil { order.append(day) }
            byDay[day, default: []].append(alert)
        }
        return order.map { day in
            AlertDay(id: day, name: name(of: day, now: now, calendar: calendar, locale: locale),
                     heading: heading(of: day, now: now, calendar: calendar, locale: locale),
                     isToday: calendar.isDate(day, inSameDayAs: now), alerts: byDay[day] ?? [])
        }
    }

    /// The heading's words, with plain spaces.
    static func name(of day: Date, now: Date, calendar: Calendar, locale: Locale = .current) -> String {
        heading(of: day, now: now, calendar: calendar, locale: locale).replacingOccurrences(of: "\u{A0}", with: " ")
    }

    /// The date has its weekday, and its year only where that is not this one.
    static func heading(of day: Date, now: Date, calendar: Calendar, locale: Locale = .current) -> String {
        if calendar.isDate(day, inSameDayAs: now) { return "Today" }
        if let before = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(day, inSameDayAs: before) {
            return "Yesterday"
        }
        let date = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
            .weekday(.wide).month(.wide).day()
        let thisYear: Bool = calendar.isDate(day, equalTo: now, toGranularity: .year)
        let text: AttributedString = day.formatted((thisYear ? date : date.year()).attributedStyle)
        // The day and the month, in whichever order the phone's region
        // writes them.
        let parts = text.runs.filter { $0.dateField == .day || $0.dateField == .month }.map(\.range)
        guard let start = parts.first?.lowerBound, let end = parts.last?.upperBound else { return String(text.characters) }
        return String(text[..<start].characters)
            + String(text[start..<end].characters).replacingOccurrences(of: " ", with: "\u{A0}")
            + String(text[end...].characters)
    }

    /// When one of the day's alerts came. Today's is its age. Under an
    /// earlier day an age would only repeat the day's name ("yesterday"), so
    /// there it is the time of day; VoiceOver, which can come to a row
    /// without its heading, hears the day with it.
    func time(of alert: PhoneAlert, now: Date, calendar: Calendar, locale: Locale = .current) -> AlertTime {
        if isToday {
            let came: Date = min(alert.firedAt, now)
            return AlertTime(drawn: AlertRow.relative(came, to: now, style: .short),
                             spoken: AlertRow.relative(came, to: now, style: .full))
        }
        let time: String = alert.firedAt.formatted(Date.FormatStyle(
            date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: calendar.timeZone))
        return AlertTime(drawn: time, spoken: "\(name), \(time)")
    }
}

/// When an alert came: as its row draws it, and as VoiceOver reads it.
struct AlertTime: Equatable, Sendable {
    let drawn: String
    let spoken: String
}

/// What a list of alerts tells its days and ages by: the phone's calendar and
/// time zone, as they are at each look, and a look every minute (the ages)
/// and at each midnight (the days), so that both stay right while the app
/// stays open.
struct AlertClock: TimelineSchedule {
    var calendar: Calendar = .autoupdatingCurrent

    func entries(from start: Date, mode: TimelineScheduleMode) -> UnfoldFirstSequence<Date> {
        sequence(first: start) { now in
            let minute: Date = now.addingTimeInterval(60)
            guard let midnight = calendar.dateInterval(of: .day, for: now)?.end else { return minute }
            return min(minute, midnight)
        }
    }
}
