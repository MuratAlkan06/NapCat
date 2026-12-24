import Foundation
@testable import NapCatPhone
import SwiftUI
import Testing

/// The days alerts stand under: the phone's calendar and time zone, right
/// across midnight and with a Mac clock a little ahead, and when each row
/// says its alert came.
@Suite struct AlertDayTests {
    static let english = Locale(identifier: "en_US")

    static func calendar(_ zone: String, _ kind: Calendar.Identifier = .gregorian) -> Calendar {
        var calendar = Calendar(identifier: kind)
        calendar.timeZone = TimeZone(identifier: zone)!
        calendar.locale = english
        return calendar
    }

    static let berlin = calendar("Europe/Berlin")

    static func at(_ text: String, in calendar: Calendar = berlin) -> Date {
        let parts: [Int] = text.split { "- :".contains($0) }.map { Int($0)! }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2],
                                                  hour: parts[3], minute: parts[4], second: parts.count > 5 ? parts[5] : 0))!
    }

    static func alert(_ firedAt: Date) -> PhoneAlert {
        PhoneAlert(body: "Claude is waiting for you", lane: .session, firedAt: firedAt)
    }

    static func names(_ fired: [Date], now: Date, calendar: Calendar = berlin) -> [String] {
        AlertDay.days(fired.map(alert), now: now, calendar: calendar, locale: english).map(\.name)
    }

    // MARK: The days

    @Test func alertsStandUnderTheirDaysInTheListsOrder() {
        let now: Date = Self.at("2026-12-23 18:17")
        let fired: [Date] = ["2026-12-23 18:15", "2026-12-23 00:00", "2026-12-22 23:59:59", "2026-12-22 00:00", "2026-12-21 09:00",
                             "2026-12-07 09:00", "2025-12-23 18:17"].map { Self.at($0) }
        let days = AlertDay.days(fired.map(Self.alert), now: now, calendar: Self.berlin, locale: Self.english)
        #expect(days.map(\.name) == ["Today", "Yesterday", "Monday, December 21", "Monday, December 7", "Tuesday, December 23, 2025"])
        #expect(days.map(\.alerts.count) == [2, 2, 1, 1, 1])
        #expect(days.map(\.isToday) == [true, false, false, false, false])
        #expect(days.flatMap(\.alerts) == fired.map(Self.alert), "every alert once, in the list's order")
        #expect(Set(days.map(\.id)).count == days.count)
        #expect(AlertDay.days([], now: now, calendar: Self.berlin).isEmpty)
    }

    /// One instant, two phones: each has the days of its own time zone.
    @Test func theDaysAreThePhonesTimeZones() {
        let now: Date = Self.at("2026-12-23 01:30")
        let fired: [Date] = [now.addingTimeInterval(-3600), now.addingTimeInterval(-7200)]
        #expect(Self.names(fired, now: now) == ["Today", "Yesterday"])
        #expect(Self.names(fired, now: now, calendar: Self.calendar("America/Los_Angeles")) == ["Today"])
        #expect(Self.names(fired, now: now, calendar: Self.calendar("Asia/Tokyo")) == ["Today"])
    }

    /// The date is written in the phone's own calendar.
    @Test func theDatesAreThePhonesCalendars() {
        let now: Date = Self.at("2026-12-23 12:00")
        let name: String = AlertDay.name(of: now.addingTimeInterval(-40 * 86_400), now: now,
                                         calendar: Self.calendar("Europe/Berlin", .hebrew), locale: Self.english)
        #expect(name.contains("Kislev"), "\(name)")
        #expect(!name.contains("November"))
    }

    /// As a heading draws it, a date has an unbreakable space between its day
    /// and its month, in the order the phone's region writes them. The name,
    /// which VoiceOver reads with a row's time, has plain spaces.
    @Test func aDatesDayStaysWithItsMonth() {
        let now: Date = Self.at("2026-12-23 12:00")
        func drawn(_ day: String, _ region: String) -> String {
            let (day, locale): (Date, Locale) = (Self.at("\(day) 00:00"), Locale(identifier: region))
            let heading: String = AlertDay.heading(of: day, now: now, calendar: Self.berlin, locale: locale)
            #expect(AlertDay.name(of: day, now: now, calendar: Self.berlin, locale: locale) == heading.replacingOccurrences(of: "\u{A0}", with: " "))
            return heading.replacingOccurrences(of: "\u{A0}", with: "~")
        }
        #expect(drawn("2026-09-30", "en_US") == "Wednesday, September~30")
        #expect(drawn("2025-12-31", "en_US") == "Wednesday, December~31, 2025")
        #expect(drawn("2025-12-31", "en_GB").hasSuffix(" 31~December 2025"), "\(drawn("2025-12-31", "en_GB"))")
        #expect(drawn("2026-12-23", "en_US") == "Today" && drawn("2026-12-22", "en_US") == "Yesterday")
        let days = AlertDay.days([Self.alert(Self.at("2026-12-21 09:00"))], now: now, calendar: Self.berlin, locale: Self.english)
        #expect(days.map(\.heading) == ["Monday, December\u{A0}21"] && days.map(\.name) == ["Monday, December 21"])
    }

    /// Days of 23 and 25 hours, one of them without a midnight, and the turn
    /// of a year.
    @Test func yesterdayIsTheDayBefore() {
        let brazil = Self.calendar("America/Sao_Paulo")
        // 2018-11-04 began at 01:00 there.
        #expect(Self.names([Self.at("2018-11-04 01:00", in: brazil), Self.at("2018-11-03 23:59", in: brazil), Self.at("2018-11-02 12:00", in: brazil)],
                           now: Self.at("2018-11-04 23:30", in: brazil), calendar: brazil) == ["Today", "Yesterday", "Friday, November 2"])
        #expect(Self.names([Self.at("2018-11-04 01:10", in: brazil)], now: Self.at("2018-11-05 00:05", in: brazil), calendar: brazil) == ["Yesterday"])
        for (day, before) in [("2026-10-25", "2026-10-24"), ("2026-10-26", "2026-10-25"), ("2026-03-29", "2026-03-28"), ("2026-03-30", "2026-03-29")] {
            for hour in ["00:00", "02:30", "23:59"] {
                #expect(Self.names([Self.at("\(before) 00:00"), Self.at("\(before) 23:59")], now: Self.at("\(day) \(hour)")) == ["Yesterday"], "\(day) \(hour)")
            }
        }
        #expect(Self.names([Self.at("2026-12-31 23:00"), Self.at("2026-12-30 23:00")], now: Self.at("2027-01-01 08:00"))
            == ["Yesterday", "Wednesday, December 30, 2026"])
    }

    /// A Mac clock that runs ahead: its alert came now, before midnight and
    /// after it, and no day is ever in the future.
    @Test func anAlertFromAheadCameNow() throws {
        let fired: Date = Self.at("2026-12-24 00:02")
        for (now, count) in [("2026-12-23 23:58", 2), ("2026-12-24 00:00", 1), ("2026-12-24 00:01", 1)] {
            let now: Date = Self.at(now)
            let days = AlertDay.days([Self.alert(fired), Self.alert(Self.at("2026-12-23 20:00"))], now: now, calendar: Self.berlin)
            #expect(days.first?.name == "Today" && days.first?.alerts.count == count, "\(now)")
            let time: AlertTime = try #require(days.first).time(of: Self.alert(fired), now: now, calendar: Self.berlin)
            #expect(time.spoken == AlertRow.relative(now, to: now, style: .full))
            #expect(time.drawn == AlertRow.relative(now, to: now, style: .short))
        }
    }

    // MARK: When an alert came

    /// Today it is an age, as before. Under an earlier day the row has the
    /// time of day, and VoiceOver the day too.
    @Test func todaysRowsHaveAnAgeAndEarlierOnesTheTimeOfDay() throws {
        let now: Date = Self.at("2026-12-23 18:17")
        let fired: [Date] = [Self.at("2026-12-23 04:17"), Self.at("2026-12-22 22:07"), Self.at("2026-12-21 09:05")]
        let days = AlertDay.days(fired.map(Self.alert), now: now, calendar: Self.berlin, locale: Self.english)
        let times: [AlertTime] = days.map { $0.time(of: $0.alerts[0], now: now, calendar: Self.berlin, locale: Self.english) }
        #expect(times[0] == AlertTime(drawn: AlertRow.relative(fired[0], to: now, style: .short), spoken: AlertRow.relative(fired[0], to: now, style: .full)))
        func plain(_ text: String) -> String { text.replacingOccurrences(of: "\u{202F}", with: " ") }
        #expect(times[1...].map { plain($0.drawn) } == ["10:07 PM", "9:05 AM"])
        #expect(times[1...].map { plain($0.spoken) } == ["Yesterday, 10:07 PM", "Monday, December 21, 9:05 AM"])
        // The phone's own way to write a time.
        #expect(days[1].time(of: days[1].alerts[0], now: now, calendar: Self.berlin, locale: Locale(identifier: "en_GB")).drawn == "22:07")
        let tokyo = Self.calendar("Asia/Tokyo")
        #expect(plain(days[1].time(of: days[1].alerts[0], now: now, calendar: tokyo, locale: Self.english).drawn) == "6:07 AM")
    }

    // MARK: The clock

    static func ticks(_ from: Date, _ count: Int, _ calendar: Calendar) -> [Date] {
        Array(AlertClock(calendar: calendar).entries(from: from, mode: .normal).prefix(count))
    }

    /// A look every minute from the first one on, and one at midnight itself.
    @Test func theClockLooksEveryMinuteAndAtMidnight() {
        #expect(Self.ticks(Self.at("2026-12-23 23:58:30"), 5, Self.berlin)
            == ["2026-12-23 23:58:30", "2026-12-23 23:59:30", "2026-12-24 00:00:00", "2026-12-24 00:01:00", "2026-12-24 00:02:00"].map { Self.at($0) })
        // A day that begins at 01:00.
        let brazil = Self.calendar("America/Sao_Paulo")
        #expect(Self.ticks(Self.at("2018-11-03 23:59:20", in: brazil), 3, brazil).last == Self.at("2018-11-04 01:01:00", in: brazil))
        let day: [Date] = Self.ticks(Self.at("2026-10-24 23:00:10"), 3000, Self.berlin)
        #expect(zip(day, day.dropFirst()).allSatisfy { $0 < $1 && $1.timeIntervalSince($0) <= 60 }, "never late, never still")
    }

    /// Unless it is given another, it is the phone's own, as it is at each
    /// look: a time zone changed on the way changes the days.
    @Test func theClockIsThePhones() {
        #expect(AlertClock().calendar == .autoupdatingCurrent)
        #expect(AlertClock().calendar != Calendar.current, "vacuity: a snapshot is another value")
    }

    @MainActor private final class Seen {
        var days: [String] = []
    }

    /// The live view, open across a midnight a few seconds away: the day's
    /// name turns by itself, and the row stays.
    @Test @MainActor func theDayTurnsWhileTheListIsOpen() async throws {
        let ahead = 4
        let now = Date.now
        var offset: Int = 86_400 - Int(now.timeIntervalSince1970) % 86_400 - ahead
        if offset > 43_200 { offset -= 86_400 }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(secondsFromGMT: offset))
        let seen = Seen()
        let list = AlertDays(alerts: [Self.alert(now.addingTimeInterval(-120))], clock: AlertClock(calendar: calendar)) { day, _ in
            let _ = seen.days.append(day)
            Text(day)
        }
        let live = try LiveView(list, size: CGSize(width: 390, height: 400))
        defer { live.close() }
        #expect(seen.days.last == "Today")
        let end = now.addingTimeInterval(20)
        while seen.days.last != "Yesterday" && Date.now < end { try await live.run() }
        #expect(seen.days.last == "Yesterday", "\(seen.days)")
        #expect(Date.now >= now.addingTimeInterval(TimeInterval(ahead) - 1.5), "not before midnight")
    }
}
