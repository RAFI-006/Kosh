import Domain

extension AssistantTools {
    /// `getPersonActivity`: everything with one person, oldest first.
    public func activity(with person: Person) async throws(AssistantToolError) -> [PersonActivity] {
        do { return try await getPersonActivity.execute(personID: person.id) } catch { throw .unavailable }
    }

    /// Requests still waiting: `.outgoing` is who owes you, `.incoming` is what you owe.
    public func pendingRequests(_ direction: PaymentRequest.Direction) async throws(AssistantToolError) -> [PaymentRequest] {
        do {
            return try await getRequests.execute().filter { $0.direction == direction && $0.status == .pending }
        } catch {
            throw .unavailable
        }
    }
}
