import Foundation
import Domain

/// Totals for a period, computed in Swift from real transactions.
public struct SpendingSummary: Equatable, Sendable {
    public struct PersonTotal: Equatable, Sendable, Identifiable {
        public let person: Person
        public let sent: Money
        public let received: Money
        public var id: Person.ID { person.id }
    }

    /// "this month", "last month", "this week".
    public let periodTitle: String
    public let interval: DateInterval
    public let totalSent: Money
    public let totalReceived: Money
    public let transactionCount: Int
    /// Most money sent first.
    public let byPerson: [PersonTotal]

    public init(periodTitle: String, interval: DateInterval, transactions: [Transaction]) {
        self.periodTitle = periodTitle
        self.interval = interval
        transactionCount = transactions.count
        var sent: [Person.ID: Int64] = [:]
        var received: [Person.ID: Int64] = [:]
        var people: [Person.ID: Person] = [:]
        for transaction in transactions {
            people[transaction.counterparty.id] = transaction.counterparty
            switch transaction.direction {
            case .sent: sent[transaction.counterparty.id, default: 0] += transaction.amount.paise
            case .received: received[transaction.counterparty.id, default: 0] += transaction.amount.paise
            }
        }
        totalSent = Money(paise: sent.values.reduce(0, +))
        totalReceived = Money(paise: received.values.reduce(0, +))
        byPerson = people.values
            .map { PersonTotal(person: $0, sent: Money(paise: sent[$0.id] ?? 0), received: Money(paise: received[$0.id] ?? 0)) }
            .sorted { ($0.sent, $0.received, $0.person.name) > ($1.sent, $1.received, $1.person.name) }
    }
}

/// A named stretch of time the assistant understands.
public enum Period: Equatable, Sendable {
    case today, thisWeek, thisMonth, lastMonth

    public var title: String {
        switch self {
        case .today: "today"
        case .thisWeek: "this week"
        case .thisMonth: "this month"
        case .lastMonth: "last month"
        }
    }

    public func interval(now: Date, calendar: Calendar) -> DateInterval {
        switch self {
        case .today:
            return calendar.dateInterval(of: .day, for: now)!
        case .thisWeek:
            return calendar.dateInterval(of: .weekOfYear, for: now)!
        case .thisMonth:
            return calendar.dateInterval(of: .month, for: now)!
        case .lastMonth:
            let lastMonth = calendar.date(byAdding: .month, value: -1, to: now)!
            return calendar.dateInterval(of: .month, for: lastMonth)!
        }
    }

    /// Finds "last month", "this week" or "today" in text; defaults to this month.
    public static func mentioned(in text: String) -> Period {
        let text = text.lowercased()
        if text.contains("last month") { return .lastMonth }
        if text.contains("this week") || text.contains("past week") { return .thisWeek }
        if text.contains("today") { return .today }
        return .thisMonth
    }
}
