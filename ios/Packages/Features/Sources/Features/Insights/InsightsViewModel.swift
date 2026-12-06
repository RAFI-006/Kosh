import Foundation
import Observation
import AI
import Domain
import DesignSystem

/// One month's money, set against the period before it. Every number is
/// added up in Swift from real transactions; nothing is estimated.
struct MonthInsight: Equatable {
    let summary: SpendingSummary
    let previous: SpendingSummary
    /// What `previous` covers, for sentences: "this time last month", "October".
    let comparisonTitle: String
    /// Largest payment you sent this month.
    let biggestPayment: Transaction?

    /// Rounded change in money sent; `nil` when there's nothing to compare with.
    var sentChangePercent: Int? {
        guard previous.totalSent > .zero else { return nil }
        let change = Double(summary.totalSent.paise - previous.totalSent.paise) / Double(previous.totalSent.paise)
        return Int((change * 100).rounded())
    }

    /// People you sent money to, most first.
    var paidPeople: [SpendingSummary.PersonTotal] {
        summary.byPerson.filter { $0.sent > .zero }
    }

    /// Plain sentences about the month, worked out from the numbers above.
    var notes: [String] {
        var notes: [String] = []
        if let top = paidPeople.first {
            let share = Int((Double(top.sent.paise) / Double(summary.totalSent.paise) * 100).rounded())
            notes.append("Most went to \(top.person.name): \(Self.money(top.sent)), \(share)% of what you sent.")
        }
        if let percent = sentChangePercent {
            switch percent {
            case 0: notes.append("You sent about the same as \(comparisonTitle).")
            case 1...: notes.append("You sent \(percent)% more than \(comparisonTitle) (\(Self.money(previous.totalSent))).")
            default: notes.append("You sent \(-percent)% less than \(comparisonTitle) (\(Self.money(previous.totalSent))).")
            }
        } else if summary.totalSent > .zero {
            notes.append("You didn't send anything \(comparisonTitle), so there's nothing to compare yet.")
        }
        if let biggest = biggestPayment {
            let note = biggest.note.map { " for \($0)" } ?? ""
            notes.append("Biggest payment: \(Self.money(biggest.amount)) to \(biggest.counterparty.firstName)\(note).")
        }
        if summary.totalReceived > summary.totalSent {
            notes.append("You received \(Self.money(summary.totalReceived - summary.totalSent)) more than you sent.")
        }
        return notes
    }

    private static func money(_ money: Money) -> String { KoshMoney.short(paise: money.paise) }
}

extension Person {
    var firstName: String { name.split(separator: " ").first.map(String.init) ?? name }
}

/// Loads the Insights screen: this month or last, against the period before.
@MainActor
@Observable
final class InsightsViewModel {
    enum Month: String, CaseIterable, Identifiable {
        case current = "This month"
        case previous = "Last month"
        var id: Self { self }
    }

    var month: Month = .current
    private(set) var insight: MonthInsight?
    private(set) var errorMessage: String?

    private let tools: AssistantTools
    private let now: () -> Date
    private let calendar: Calendar

    init(tools: AssistantTools, now: @escaping () -> Date = Date.init, calendar: Calendar = .current) {
        self.tools = tools
        self.now = now
        self.calendar = calendar
    }

    /// The month on screen and what it's compared with.
    ///
    /// This month runs to now and is set against the same days of last
    /// month, so a half-finished month isn't compared with a whole one.
    /// Last month is set against the whole month before it.
    func periods() -> (current: DateInterval, previous: DateInterval, title: String, comparisonTitle: String) {
        let now = now()
        let thisMonth = calendar.dateInterval(of: .month, for: now)!
        switch month {
        case .current:
            let current = DateInterval(start: thisMonth.start, end: now)
            let lastMonthStart = calendar.date(byAdding: .month, value: -1, to: thisMonth.start)!
            // Adding a month clamps (31 Mar → 28 Feb), so this stays inside last month.
            let sameMomentLastMonth = calendar.date(byAdding: .month, value: -1, to: now)!
            return (current, DateInterval(start: lastMonthStart, end: sameMomentLastMonth), monthName(now), "this time last month")
        case .previous:
            let lastMonth = calendar.dateInterval(of: .month, for: calendar.date(byAdding: .month, value: -1, to: now)!)!
            let monthBefore = calendar.dateInterval(of: .month, for: calendar.date(byAdding: .month, value: -2, to: now)!)!
            return (lastMonth, monthBefore, monthName(lastMonth.start), monthName(monthBefore.start))
        }
    }

    func load() async {
        let (current, previous, title, comparisonTitle) = periods()
        do {
            // One read covers both periods; the tool stops paging once it's past them.
            let all = try await tools.transactions(in: DateInterval(start: previous.start, end: current.end))
            // `DateInterval.contains` includes its end; a month's end is the next month's start.
            func within(_ interval: DateInterval) -> [Transaction] {
                all.filter { $0.date >= interval.start && $0.date < interval.end }
            }
            let thisPeriod = within(current)
            insight = MonthInsight(
                summary: SpendingSummary(periodTitle: title, interval: current, transactions: thisPeriod),
                previous: SpendingSummary(periodTitle: comparisonTitle, interval: previous, transactions: within(previous)),
                comparisonTitle: comparisonTitle,
                biggestPayment: thisPeriod.filter { $0.direction == .sent }.max { $0.amount < $1.amount }
            )
            errorMessage = nil
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = error.message
        }
    }

    private func monthName(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).month(.wide))
    }
}
