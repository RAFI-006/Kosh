import Foundation
import Testing
import Domain
@testable import KoshData

/// Runs the real repositories against `MockServer`: endpoint → JSON → DTO → domain.
struct MockServerTests {
    private let client = APIClient.mock(server: MockServer(now: { Date(timeIntervalSince1970: 1_796_000_000) }))
    private var accounts: AccountRepositoryImpl { AccountRepositoryImpl(client: client) }
    private var transactions: TransactionRepositoryImpl { TransactionRepositoryImpl(client: client) }
    private var people: PersonRepositoryImpl { PersonRepositoryImpl(client: client) }
    private var transfers: TransferRepositoryImpl { TransferRepositoryImpl(client: client) }
    private var requests: PaymentRequestRepositoryImpl { PaymentRequestRepositoryImpl(client: client) }

    private let amit = Person(id: "p2", name: "Amit Shah", handle: "amit")

    private func balance(_ accountID: String) async throws -> Money {
        try #require(try await accounts.accounts().first { $0.id == accountID }).balance
    }

    // MARK: Reads

    @Test func seededAccounts() async throws {
        let list = try await accounts.accounts()
        #expect(list.map(\.id) == ["a1", "a2"])
        #expect(list[0].kind == .savings)
        #expect(list[0].balance == Money(paise: 12_550_000))
    }

    @Test func transactionsPageThroughHistory() async throws {
        var cursor: String?
        var all: [Transaction] = []
        repeat {
            let page = try await transactions.transactions(cursor: cursor)
            #expect(page.transactions.count <= MockServer.pageSize)
            all += page.transactions
            cursor = page.nextCursor
        } while cursor != nil

        #expect(all.count == 24)
        #expect(Set(all.map(\.id)).count == 24)
        #expect(all.map(\.date) == all.map(\.date).sorted(by: >), "newest first")
    }

    @Test func badCursorIsAServerError() async {
        await #expect(throws: APIError.server(status: 400, code: "invalid_cursor", message: "That page doesn't exist.")) {
            try await transactions.transactions(cursor: "abc")
        }
    }

    @Test(arguments: ["ami", "@amit", "AMIT", "98000 00002", "+919800000002"])
    func searchFindsAmit(query: String) async throws {
        let found = try await people.search(query: query)
        #expect(found.map(\.id) == ["p2"])
    }

    @Test func searchNeverReturnsYou() async throws {
        #expect(try await people.search(query: "rafi").isEmpty)
    }

    @Test func activityWithAPerson() async throws {
        let items = try await people.activity(with: "p3")
        #expect(!items.isEmpty)
        for item in items {
            switch item {
            case .transaction(let transaction): #expect(transaction.counterparty.id == "p3")
            case .request(let request): #expect(request.counterparty.id == "p3")
            }
        }
        #expect(items.contains { if case .request = $0 { true } else { false } })
    }

    @Test func activityWithUnknownPerson() async {
        await #expect(throws: APIError.server(status: 404, code: "person_not_found", message: "That person doesn't exist.")) {
            try await people.activity(with: "nobody")
        }
    }

    // MARK: Transfers

    @Test func transferMovesMoneyAndShowsInHistory() async throws {
        let draft = try TransferDraft(fromAccountID: "a1", payee: amit, amount: Money(paise: 50_000), note: " Dinner ")

        let sent = try await transfers.send(draft)

        #expect(sent.direction == .sent)
        #expect(sent.amount == Money(paise: 50_000))
        #expect(sent.note == "Dinner")
        #expect(sent.reference.hasPrefix("KSH-"))
        #expect(try await balance("a1") == Money(paise: 12_500_000))
        #expect(try await transactions.transactions(cursor: nil).transactions.first?.id == sent.id)
    }

    @Test func sameDraftTwicePaysOnce() async throws {
        let draft = try TransferDraft(fromAccountID: "a1", payee: amit, amount: Money(paise: 10_000), note: nil)

        let first = try await transfers.send(draft)
        let retry = try await transfers.send(draft)

        #expect(first.id == retry.id)
        #expect(try await balance("a1") == Money(paise: 12_540_000))
    }

    @Test func transferOverBalanceFails() async throws {
        let draft = try TransferDraft(fromAccountID: "a2", payee: amit, amount: Money(paise: 4_200_001), note: nil)

        await #expect {
            try await transfers.send(draft)
        } throws: { error in
            if case APIError.server(422, "insufficient_funds", _) = error { true } else { false }
        }
        #expect(try await balance("a2") == Money(paise: 4_200_000))
    }

    @Test func cannotPayYourself() async throws {
        let me = Person(id: "p1", name: "Rafi Uddin", handle: "rafi")
        let draft = try TransferDraft(fromAccountID: "a1", payee: me, amount: Money(paise: 100), note: nil)

        await #expect(throws: APIError.server(status: 422, code: "cannot_pay_self", message: "You can't send money to yourself.")) {
            try await transfers.send(draft)
        }
    }

    // MARK: Requests

    @Test func createRequest() async throws {
        let created = try await requests.create(from: "p2", amount: Money(paise: 30_000), note: "Lunch")

        #expect(created.direction == .outgoing)
        #expect(created.status == .pending)
        #expect(created.counterparty.id == "p2")
        #expect(try await requests.requests().first?.id == created.id)
    }

    @Test func payIncomingRequest() async throws {
        let transaction = try await requests.pay("r1")

        #expect(transaction.counterparty.id == "p3")
        #expect(transaction.amount == Money(paise: 80_000))
        #expect(try await balance("a1") == Money(paise: 12_470_000))
        #expect(try await requests.requests().first { $0.id == "r1" }?.status == .paid)

        await #expect {
            try await requests.pay("r1")
        } throws: { error in
            if case APIError.server(409, "request_not_pending", _) = error { true } else { false }
        }
    }

    @Test func declineIncomingRequest() async throws {
        let declined = try await requests.decline("r1")
        #expect(declined.status == .declined)
        #expect(try await balance("a1") == Money(paise: 12_550_000))
    }

    @Test func cannotPayYourOwnRequest() async {
        await #expect {
            try await requests.pay("r2")
        } throws: { error in
            if case APIError.server(422, "not_incoming", _) = error { true } else { false }
        }
    }

    @Test func unknownRoute() async throws {
        let (_, response) = try await MockServer().send(URLRequest(url: MockServer.baseURL.appending(path: "nope")))
        #expect(response.statusCode == 404)
    }
}
