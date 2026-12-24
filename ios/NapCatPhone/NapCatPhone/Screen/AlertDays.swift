import SwiftUI

/// A list of alerts, in one bordered block a day, a thin line between two
/// rows. The blocks lie flat: nothing in them can be tapped. It takes the
/// alerts, a clock and what stands over a day's block (`band`, given the
/// day's name as a heading draws it and whether it is the first), and knows
/// nothing about the screen it is on.
///
/// A row that arrives moves alone, on its own transition (`ListMotion`); the
/// day's first one brings its block, which moves the same way. A day that
/// turns at midnight changes its name and its rows' times, and nothing moves.
struct AlertDays<Band: View>: View {
    let alerts: [PhoneAlert]
    var clock = AlertClock()
    @ViewBuilder let band: (_ day: String, _ isFirst: Bool) -> Band

    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(clock) { context in
            let days: [AlertDay] = AlertDay.days(alerts, now: context.date, calendar: clock.calendar)
            VStack(alignment: .leading, spacing: theme.innerGap) {
                ForEach(days) { day in
                    let isFirst: Bool = day.id == days.first?.id
                    band(day.heading, isFirst)
                        .padding(.top, isFirst ? 0 : theme.sectionGap - theme.innerGap)
                    // One flattened block, so a fade never shows its fill
                    // through its border.
                    block(day, now: context.date)
                        .compositingGroup()
                        .transition(ListMotion.transition(theme, reduceMotion: reduceMotion))
                }
            }
        }
    }

    private func block(_ day: AlertDay, now: Date) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(day.alerts) { alert in
                AlertRow(alert: alert, time: day.time(of: alert, now: now, calendar: clock.calendar))
                    .overlay(alignment: .top) {
                        if alert.id != day.alerts.first?.id { divider }
                    }
                    .transition(ListMotion.transition(theme, reduceMotion: reduceMotion))
            }
        }
        .background { ThemedSurface(fill: theme.surface, cornerRadius: theme.cornerRadius, castsShadow: false) }
    }

    /// From border to border, never over it.
    private var divider: some View {
        Rectangle()
            .fill(theme.divider)
            .frame(height: theme.dividerWidth)
            .padding(.horizontal, theme.borderWidth)
    }
}
