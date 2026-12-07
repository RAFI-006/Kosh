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

// MARK: - Payment requests

private actor RecordingRequests: PaymentRequestRepository {
    let stored: [PaymentRequest]
    private(set) var paid: [PaymentRequest.ID] = []
    private(set) var declined: [PaymentRequest.ID] = []
    init(_ stored: [PaymentRequest]) { self.stored = stored }

    func requests() async throws -> [PaymentRequest] { stored }
    func create(from personID: Person.ID, amount: Money, note: String?) async throws -> PaymentRequest { stored[0] }
    func pay(_ requestID: PaymentRequest.ID) async throws -> Transaction {
        paid.append(requestID)
        let request = stored.first { $0.id == requestID }!
        return Transaction(id: "t", reference: "KSH-1", accountID: "a1", direction: .sent, amount: request.amount,
                           counterparty: request.counterparty, note: request.note, date: request.date)
    }
    func decline(_ requestID: PaymentRequest.ID) async throws -> PaymentRequest {
        declined.append(requestID)
        return stored.first { $0.id == requestID }!
    }
}

struct PaymentRequestUseCaseTests {
    private static let priya = Person(id: "p3", name: "Priya Nair", handle: "priya")

    private static func request(_ id: String, _ direction: PaymentRequest.Direction, _ status: PaymentRequest.Status, age: Double) -> PaymentRequest {
        PaymentRequest(id: id, direction: direction, counterparty: priya, amount: Money(paise: 80_000),
                       note: nil, status: status, date: Date(timeIntervalSince1970: 1_000_000 - age))
    }

    @Test func listsNewestFirst() async throws {
        let repository = RecordingRequests([
            Self.request("old", .incoming, .paid, age: 100),
            Self.request("new", .outgoing, .pending, age: 1),
        ])
        let list = try await GetPaymentRequestsUseCase(repository: repository).execute()
        #expect(list.map(\.id) == ["new", "old"])
    }

    @Test func paysOnlyPendingIncoming() async throws {
        let pending = Self.request("r1", .incoming, .pending, age: 1)
        let mine = Self.request("r2", .outgoing, .pending, age: 1)
        let done = Self.request("r3", .incoming, .paid, age: 1)
        let repository = RecordingRequests([pending, mine, done])
        let pay = PayRequestUseCase(repository: repository)

        _ = try await pay.execute(pending)
        await #expect(throws: TransferError.self) { try await pay.execute(mine) }
        await #expect(throws: TransferError.self) { try await pay.execute(done) }
        #expect(await repository.paid == ["r1"])
    }

    @Test func declinesOnlyPendingIncoming() async throws {
        let pending = Self.request("r1", .incoming, .pending, age: 1)
        let mine = Self.request("r2", .outgoing, .pending, age: 1)
        let repository = RecordingRequests([pending, mine])
        let decline = DeclineRequestUseCase(repository: repository)

        _ = try await decline.execute(pending)
        await #expect(throws: TransferError.self) { try await decline.execute(mine) }
        #expect(await repository.declined == ["r1"])
    }
}

// MARK: - Pay codes

struct PayCodeTests {
    @Test func roundTrips() {
        let code = PayCode(handle: "amit", amount: Money(paise: 25_000))
        #expect(code.url.absoluteString == "kosh://pay?handle=amit&amount=25000")
        #expect(PayCode(scanned: code.url.absoluteString) == code)
        #expect(PayCode(scanned: "kosh://pay?handle=rafi") == PayCode(handle: "rafi"))
    }

    @Test func handlesAreCaseInsensitive() {
        #expect(PayCode(scanned: " KOSH://pay?handle=Priya ")?.handle == "priya")
    }

    @Test(arguments: [
        "https://example.com/pay?handle=amit",
        "kosh://send?handle=amit",
        "kosh://pay",
        "kosh://pay?handle=",
        "kosh://pay?handle=a%20b",
        "kosh://pay?handle=amit&amount=-5",
        "kosh://pay?handle=amit&amount=lots",
        "not a code",
    ])
    func rejectsAnythingElse(text: String) {
        #expect(PayCode(scanned: text) == nil)
    }
}

// MARK: - Payees

struct NewPayeeTests {
    @Test func cleansValidDetails() throws {
        let payee = try NewPayee(name: "  Sana   Khan ", accountNumber: "1234 5678 9012", confirmAccountNumber: "123456789012", ifsc: " hdfc0001234 ")
        #expect(payee.name == "Sana Khan")
        #expect(payee.accountNumber == "123456789012")
        #expect(payee.ifsc == "HDFC0001234")
    }

    @Test(arguments: [
        ("A", "123456789", "123456789", "HDFC0001234", PayeeError.nameInvalid),
        ("Sana 123", "123456789", "123456789", "HDFC0001234", .nameInvalid),
        ("Sana", "12345678", "12345678", "HDFC0001234", .accountNumberInvalid),
        ("Sana", "1234567890123456789", "1234567890123456789", "HDFC0001234", .accountNumberInvalid),
        ("Sana", "12345678a", "12345678a", "HDFC0001234", .accountNumberInvalid),
        ("Sana", "123456789", "123456780", "HDFC0001234", .accountNumbersDontMatch),
        ("Sana", "123456789", "123456789", "HDFC1001234", .ifscInvalid),
        ("Sana", "123456789", "123456789", "HDF00001234", .ifscInvalid),
        ("Sana", "123456789", "123456789", "HDFC000123", .ifscInvalid),
    ])
    func rejectsBadDetails(name: String, number: String, confirm: String, ifsc: String, expected: PayeeError) {
        #expect(throws: expected) {
            try NewPayee(name: name, accountNumber: number, confirmAccountNumber: confirm, ifsc: ifsc)
        }
    }

    @Test func personDetailPrefersTheBankAccount() {
        let both = Person(id: "p", name: "A", handle: "a", account: PayeeAccount(lastFour: "1234", ifsc: "SBIN0000001"))
        #expect(both.detail == "A/c •••• 1234 · SBIN0000001")
        #expect(Person(id: "p", name: "A", handle: "a").detail == "@a")
    }
}

private actor FakePayees: PayeeRepository {
    var list: [Person]
    init(_ list: [Person]) { self.list = list }
    func payees() async throws -> [Person] { list }
    func add(_ payee: NewPayee) async throws -> Person {
        let person = Person(id: "new", name: payee.name)
        list.append(person)
        return person
    }
}

struct PayeeUseCaseTests {
    @Test func payeesAreSortedByName() async throws {
        let repository = FakePayees([Person(id: "2", name: "rahul"), Person(id: "1", name: "Amit"), Person(id: "3", name: "Priya")])
        let names = try await GetPayeesUseCase(repository: repository).execute().map(\.name)
        #expect(names == ["Amit", "Priya", "rahul"])
    }

    @Test func addPassesThePayeeOn() async throws {
        let repository = FakePayees([])
        let payee = try NewPayee(name: "Sana", accountNumber: "123456789", confirmAccountNumber: "123456789", ifsc: "HDFC0001234")
        let added = try await AddPayeeUseCase(repository: repository).execute(payee)
        #expect(added.name == "Sana")
        #expect(try await repository.payees().count == 1)
    }
}
