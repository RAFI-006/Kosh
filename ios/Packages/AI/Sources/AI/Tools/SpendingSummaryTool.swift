import Domain

extension AssistantTools {
    /// `spendingSummary`: totals per person for a period. The maths is
    /// Swift, so the numbers are exact whatever the model says.
    public func spendingSummary(for period: Period) async throws(AssistantToolError) -> SpendingSummary {
        let interval = period.interval(now: now(), calendar: calendar)
        let found = try await transactions(in: interval)
        return SpendingSummary(periodTitle: period.title, interval: interval, transactions: found)
    }
}
