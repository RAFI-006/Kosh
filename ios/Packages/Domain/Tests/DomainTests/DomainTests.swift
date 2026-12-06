import Foundation
import Testing
@testable import Domain

private let amit = Person(id: "p2", name: "Amit", handle: "amit")

// MARK: - Fakes

/// Records what the use case asked for and returns canned answers.
private final class FakePersonRepository: PersonRepository, @unchecked Sendable {
    var searchedQueries: [String] = []
    var people: [Person] = [amit]
    var activityItems: [PersonActivity] = []

    func search(query: String) async throws -> [Person] {
        searchedQueries.append(query)
        return people
    }

    func activity(with personID: Person.ID) async throws -> [PersonActivity] {
        activityItems
    }
}

private final class FakePaymentRequestRepository: PaymentRequestRepository, @unchecked Sendable {
    var created: [(personID: Person.ID, amount: Money, note: String?)] = []

    func requests() async throws -> [PaymentRequest] { [] }

    func create(from personID: Person.ID, amount: Money, note: String?) async throws -> PaymentRequest {
        created.append((personID, amount, note))
        return PaymentRequest(
            id: "r1", direction: .outgoing, counterparty: amit,
            amount: amount, note: note, status: .pending, date: Date()
        )
    }

    func pay(_ requestID: PaymentRequest.ID) async throws -> Transaction { fatalError("unused") }
    func decline(_ requestID: PaymentRequest.ID) async throws -> PaymentRequest { fatalError("unused") }
}

private func transaction(id: String, at seconds: TimeInterval) -> Transaction {
    Transaction(
        id: id, reference: "KSH-\(id)", accountID: "a1", direction: .sent,
        amount: Money(paise: 100), counterparty: amit, note: nil,
        date: Date(timeIntervalSince1970: seconds)
    )
}

// MARK: - Tests

struct FindPersonUseCaseTests {
    @Test func trimsAndDropsLeadingAt() async throws {
        let repository = FakePersonRepository()
        let result = try await FindPersonUseCase(repository: repository).execute(query: "  @amit ")
        #expect(repository.searchedQueries == ["amit"])
        #expect(result == [amit])
    }

    @Test(arguments: ["", "   ", "@", " @ "])
    func blankQueryReturnsNoOneWithoutSearching(query: String) async throws {
        let repository = FakePersonRepository()
        let result = try await FindPersonUseCase(repository: repository).execute(query: query)
        #expect(result.isEmpty)
        #expect(repository.searchedQueries.isEmpty)
    }
}

struct RequestMoneyUseCaseTests {
    @Test func rejectsZeroAndNegativeAmounts() async {
        let repository = FakePaymentRequestRepository()
        let useCase = RequestMoneyUseCase(repository: repository)
        for paise: Int64 in [0, -500] {
            await #expect(throws: DomainError.amountNotPositive) {
                try await useCase.execute(from: amit, amount: Money(paise: paise), note: nil)
            }
        }
        #expect(repository.created.isEmpty)
    }

    @Test func cleansNoteAndCreates() async throws {
        let repository = FakePaymentRequestRepository()
        let request = try await RequestMoneyUseCase(repository: repository)
            .execute(from: amit, amount: Money(paise: 120_000), note: "  movie tickets ")
        #expect(repository.created.first?.personID == "p2")
        #expect(repository.created.first?.note == "movie tickets")
        #expect(request.amount == Money(paise: 120_000))
    }
}

struct GetPersonActivityUseCaseTests {
    @Test func sortsOldestFirst() async throws {
        let repository = FakePersonRepository()
        repository.activityItems = [
            .transaction(transaction(id: "t3", at: 300)),
            .transaction(transaction(id: "t1", at: 100)),
            .transaction(transaction(id: "t2", at: 200)),
        ]
        let items = try await GetPersonActivityUseCase(repository: repository).execute(personID: "p2")
        #expect(items.map(\.id) == ["transaction-t1", "transaction-t2", "transaction-t3"])
    }
}
