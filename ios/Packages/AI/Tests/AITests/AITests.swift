import Foundation
import Testing
import Domain
@testable import AI

// MARK: - Fakes

private struct FakeError: Error {}

private actor FakeAccounts: AccountRepository {
    var result: Result<[Account], Error>
    init(_ result: Result<[Account], Error>) { self.result = result }
    func accounts() async throws -> [Account] { try result.get() }
}

/// Serves `all` in pages of `pageSize` and records which pages were read.
private actor FakeTransactions: TransactionRepository {
    let all: [Transaction]
    let pageSize: Int
    private(set) var pagesRead = 0

    init(_ all: [Transaction], pageSize: Int = 3) {
        self.all = all
        self.pageSize = pageSize
    }

    func transactions(cursor: String?) async throws -> TransactionPage {
        pagesRead += 1
        let start = cursor.flatMap(Int.init) ?? 0
        let end = min(start + pageSize, all.count)
        return TransactionPage(transactions: Array(all[start..<end]), nextCursor: end < all.count ? String(end) : nil)
    }
}

private struct FakePeople: PersonRepository {
    let people: [Person]
    func search(query: String) async throws -> [Person] {
        let query = query.lowercased()
        return people.filter { $0.name.lowercased().contains(query) || $0.handle.contains(query) }
    }
    func activity(with personID: Person.ID) async throws -> [PersonActivity] { [] }
}

private struct FakeRequests: PaymentRequestRepository {
    let all: [PaymentRequest]
    func requests() async throws -> [PaymentRequest] { all }
    func create(from personID: Person.ID, amount: Money, note: String?) async throws -> PaymentRequest { throw FakeError() }
    func pay(_ requestID: PaymentRequest.ID) async throws -> Transaction { throw FakeError() }
    func decline(_ requestID: PaymentRequest.ID) async throws -> PaymentRequest { throw FakeError() }
}

// MARK: - Data

private let amit = Person(id: "p2", name: "Amit Shah", handle: "amit")
private let amita = Person(id: "p5", name: "Amita Rao", handle: "amita")
private let priya = Person(id: "p3", name: "Priya Nair", handle: "priya")
private let rahul = Person(id: "p4", name: "Rahul Verma", handle: "rahul")

/// 6 Dec 2026, 18:00 in Kolkata.
private let now = Date(timeIntervalSince1970: 1_796_560_200)
private let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Kolkata")!
    return calendar
}()

private let savings = Account(id: "a1", name: "Savings", kind: .savings, lastFour: "4821", balance: Money(paise: 100_000))
private let current = Account(id: "a2", name: "Current", kind: .current, lastFour: "7390", balance: Money(paise: 500_000))

private func transaction(
    _ id: String, _ direction: Transaction.Direction, _ paise: Int64, _ person: Person, hoursAgo: Double
) -> Transaction {
    Transaction(
        id: id, reference: "KSH-\(id)", accountID: "a1", direction: direction,
        amount: Money(paise: paise), counterparty: person, note: nil,
        date: now.addingTimeInterval(-hoursAgo * 3600)
    )
}

/// Newest first. December started 138 hours before `now`.
private let history = [
    transaction("t1", .sent, 50_000, amit, hoursAgo: 2),
    transaction("t2", .received, 120_000, priya, hoursAgo: 5),
    transaction("t3", .sent, 80_000, priya, hoursAgo: 30),
    transaction("t4", .sent, 20_000, amit, hoursAgo: 100),
    transaction("t5", .received, 45_000, amit, hoursAgo: 120),
    // November
    transaction("t6", .sent, 95_000, priya, hoursAgo: 200),
    transaction("t7", .sent, 30_000, rahul, hoursAgo: 300),
    // October
    transaction("t8", .sent, 10_000, priya, hoursAgo: 1_000),
    transaction("t9", .sent, 10_000, priya, hoursAgo: 1_100),
]

private let requests = [
    PaymentRequest(id: "r1", direction: .incoming, counterparty: priya, amount: Money(paise: 80_000), note: "Movie", status: .pending, date: now),
    PaymentRequest(id: "r2", direction: .outgoing, counterparty: rahul, amount: Money(paise: 120_000), note: "Cab", status: .pending, date: now),
    PaymentRequest(id: "r3", direction: .outgoing, counterparty: amit, amount: Money(paise: 25_000), note: nil, status: .paid, date: now),
]

private func makeTools(
    accounts: [Account] = [savings, current],
    transactions: FakeTransactions = FakeTransactions(history),
    people: [Person] = [amit, priya, rahul],
    failing: Bool = false
) -> AssistantTools {
    AssistantTools(
        getAccounts: GetAccountsUseCase(repository: FakeAccounts(failing ? .failure(FakeError()) : .success(accounts))),
        getTransactions: GetTransactionsUseCase(repository: transactions),
        findPerson: FindPersonUseCase(repository: FakePeople(people: people)),
        getPersonActivity: GetPersonActivityUseCase(repository: FakePeople(people: people)),
        getRequests: GetPaymentRequestsUseCase(repository: FakeRequests(all: requests)),
        now: { now },
        calendar: calendar
    )
}

// MARK: - Understanding

struct PaymentIntentParsingTests {
    @Test(arguments: [
        ("Send Amit 500 for dinner", PaymentIntent(kind: .pay, personName: "Amit", amount: Money(paise: 50_000), note: "dinner")),
        ("Pay 1,200 to @priya", PaymentIntent(kind: .pay, personName: "priya", amount: Money(paise: 120_000), note: nil)),
        ("please pay Rahul Verma ₹2.5k towards the trip", PaymentIntent(kind: .pay, personName: "Rahul Verma", amount: Money(paise: 250_000), note: "the trip")),
        ("transfer amit 99.50", PaymentIntent(kind: .pay, personName: "amit", amount: Money(paise: 9_950), note: nil)),
        ("Request 1,200 from Rahul for movie tickets", PaymentIntent(kind: .request, personName: "Rahul", amount: Money(paise: 120_000), note: "movie tickets")),
        ("Ask Priya for 300", PaymentIntent(kind: .request, personName: "Priya", amount: Money(paise: 30_000), note: nil)),
        ("Pay Amit", PaymentIntent(kind: .pay, personName: "Amit", amount: nil, note: nil)),
    ])
    func understands(_ text: String, _ expected: PaymentIntent) {
        #expect(MockModelService.paymentIntent(in: text) == expected)
    }

    @Test(arguments: ["What's my balance", "Who still owes me", "How much did I pay Priya this month"])
    func ignoresQuestions(_ text: String) {
        #expect(MockModelService.paymentIntent(in: text) == nil)
    }

    @Test func refusesHugeAmounts() {
        #expect(MockModelService.parseAmount("1,00,00,00,000", thousands: false) == nil)
        #expect(MockModelService.parseAmount("1,500", thousands: false) == Money(paise: 150_000))
    }
}

// MARK: - Tools

struct AssistantToolsTests {
    @Test func findsOnePersonByNameOrHandle() async throws {
        let tools = makeTools()
        #expect(try await tools.person(named: "amit") == amit)
        #expect(try await tools.person(named: " @priya ") == priya)
    }

    @Test func exactMatchWinsOverPartial() async throws {
        let tools = makeTools(people: [amit, amita])
        #expect(try await tools.person(named: "Amit") == amit)
    }

    @Test func saysWhenNoOneOrSeveralMatch() async {
        let tools = makeTools(people: [amit, amita])
        await #expect(throws: AssistantToolError.personNotFound("Zed")) { try await tools.person(named: "Zed") }
        await #expect(throws: AssistantToolError.ambiguousPerson("ami", [amit, amita])) { try await tools.person(named: "ami") }
    }

    @Test func draftComesFromFirstAccountThatCoversIt() async throws {
        let tools = makeTools()
        let intent = PaymentIntent(kind: .pay, personName: "Amit", amount: Money(paise: 50_000), note: "dinner")
        let (draft, from) = try await tools.prepareTransfer(intent)
        #expect(from == savings)
        #expect(draft.fromAccountID == "a1")
        #expect(draft.payee == amit)
        #expect(draft.amount == Money(paise: 50_000))
        #expect(draft.note == "dinner")

        let bigger = PaymentIntent(kind: .pay, personName: "Amit", amount: Money(paise: 300_000), note: nil)
        #expect(try await tools.prepareTransfer(bigger).1 == current)
    }

    @Test func refusesDraftsItCantBack() async {
        let tools = makeTools()
        let tooMuch = PaymentIntent(kind: .pay, personName: "Amit", amount: Money(paise: 900_000), note: nil)
        await #expect(throws: AssistantToolError.notEnoughBalance(Money(paise: 900_000))) { try await tools.prepareTransfer(tooMuch) }

        let zero = PaymentIntent(kind: .pay, personName: "Amit", amount: .zero, note: nil)
        await #expect(throws: AssistantToolError.invalidAmount) { try await tools.prepareTransfer(zero) }

        let none = PaymentIntent(kind: .pay, personName: "Amit", amount: nil, note: nil)
        await #expect(throws: AssistantToolError.missingAmount(amit)) { try await tools.prepareTransfer(none) }
    }

    @Test func notesAreOneShortLine() {
        #expect(AssistantTools.clean("  dinner\nand drinks  ") == "dinner and drinks")
        #expect(AssistantTools.clean("   ") == nil)
        #expect(AssistantTools.clean(String(repeating: "x", count: 80))?.count == AssistantTools.noteLimit)
    }

    @Test func requestDraftKeepsPersonAmountAndNote() async throws {
        let intent = PaymentIntent(kind: .request, personName: "rahul", amount: Money(paise: 120_000), note: "cab")
        let draft = try await makeTools().prepareRequest(intent)
        #expect(draft.person == rahul)
        #expect(draft.amount == Money(paise: 120_000))
        #expect(draft.note == "cab")
    }

    @Test func searchStopsReadingOncePastThePeriod() async throws {
        let transactions = FakeTransactions(history, pageSize: 3)
        let tools = makeTools(transactions: transactions)
        let december = Period.thisMonth.interval(now: now, calendar: calendar)

        let found = try await tools.transactions(with: priya, direction: .sent, in: december)

        #expect(found.map(\.id) == ["t3"])
        // Page 2 (t4–t6) reaches November, so page 3 is never read.
        #expect(await transactions.pagesRead == 2)
    }

    @Test func summaryAddsUpExactly() async throws {
        let summary = try await makeTools().spendingSummary(for: .lastMonth)
        #expect(summary.periodTitle == "last month")
        #expect(summary.transactionCount == 2)
        #expect(summary.totalSent == Money(paise: 125_000))
        #expect(summary.totalReceived == .zero)
        #expect(summary.byPerson.map(\.person) == [priya, rahul])
    }

    @Test func pendingRequestsByDirection() async throws {
        let tools = makeTools()
        #expect(try await tools.pendingRequests(.outgoing).map(\.id) == ["r2"])
        #expect(try await tools.pendingRequests(.incoming).map(\.id) == ["r1"])
    }

    @Test func screensByWord() {
        let tools = makeTools()
        #expect(tools.screen(named: "History") == .transactions)
        #expect(tools.screen(named: "scan") == .qr)
        #expect(tools.screen(named: "moon") == nil)
    }
}

// MARK: - Mock model

struct MockModelServiceTests {
    let model = MockModelService()

    @Test func payMessageGivesADraftCardOnly() async {
        let reply = await model.respond(to: "Send Amit 500 for dinner.", tools: makeTools())
        guard case .transferDraft(let draft, let from) = reply.cards.first else {
            Issue.record("Expected a transfer draft, got \(reply.cards)")
            return
        }
        #expect(reply.cards.count == 1)
        #expect(draft.payee == amit)
        #expect(draft.amount == Money(paise: 50_000))
        #expect(draft.note == "dinner")
        #expect(from == savings)
        #expect(reply.steps == ["findPerson", "getAccounts", "prepareTransfer"])
    }

    @Test func requestMessageGivesARequestDraft() async {
        let reply = await model.respond(to: "Request 1,200 from Rahul for movie tickets", tools: makeTools())
        guard case .requestDraft(let draft) = reply.cards.first else {
            Issue.record("Expected a request draft, got \(reply.cards)")
            return
        }
        #expect(draft.person == rahul)
        #expect(draft.amount == Money(paise: 120_000))
    }

    @Test func toolRefusalsBecomePlainAnswers() async {
        let unknown = await model.respond(to: "Pay Zed 100", tools: makeTools())
        #expect(unknown.text == AssistantToolError.personNotFound("Zed").message)
        #expect(unknown.cards.isEmpty)

        let offline = await model.respond(to: "What's my balance?", tools: makeTools(failing: true))
        #expect(offline.text == AssistantToolError.unavailable.message)
    }

    @Test func totalPaidToSomeoneThisMonth() async {
        let reply = await model.respond(to: "How much did I pay Priya this month?", tools: makeTools())
        #expect(reply.text == "You paid Priya ₹800 this month, once.")
        #expect(reply.cards == [.transactions(title: "Paid to Priya", [history[2]])])
    }

    @Test func totalSomeonePaidMe() async {
        let reply = await model.respond(to: "How much did Amit send me", tools: makeTools())
        #expect(reply.text == "Amit paid you ₹450 this month, once.")
    }

    @Test func whoOwesMe() async {
        let reply = await model.respond(to: "Who still owes me?", tools: makeTools())
        #expect(reply.text == "Rahul still owes you ₹1,200 in total.")
        #expect(reply.cards == [.requests([requests[1]])])
    }

    @Test func balances() async {
        let reply = await model.respond(to: "What's my balance?", tools: makeTools())
        #expect(reply.text == "You have ₹6,000 across 2 accounts.")
        #expect(reply.cards == [.accounts([savings, current])])
    }

    @Test func lastMonthSummary() async {
        let reply = await model.respond(to: "Where did my money go last month?", tools: makeTools())
        #expect(reply.text == "You sent ₹1,250 and received ₹0 last month. Most went to Priya: ₹950.")
    }

    @Test func opensScreens() async {
        let reply = await model.respond(to: "Open requests", tools: makeTools())
        #expect(reply.cards == [.openScreen(.requests)])
    }

    @Test func unknownGetsHelp() async {
        let reply = await model.respond(to: "Tell me a joke", tools: makeTools())
        #expect(reply == MockModelService.help)
    }
}
