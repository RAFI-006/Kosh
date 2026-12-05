import Foundation
import Testing
import Domain
@testable import KoshData

struct DTOMappingTests {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(type, from: Data(json.utf8))
    }

    private let amitJSON = #"{ "id": "p2", "name": "Amit", "handle": "amit" }"#

    @Test func account() throws {
        let dto = try decode(AccountDTO.self, #"""
        { "id": "a1", "name": "Savings", "kind": "savings", "lastFour": "4821", "balancePaise": 12550000 }
        """#)
        let account = try dto.toDomain()
        #expect(account.kind == .savings)
        #expect(account.balance == Money(paise: 12_550_000))
    }

    @Test func unknownAccountKindThrows() throws {
        let dto = try decode(AccountDTO.self, #"""
        { "id": "a1", "name": "Card", "kind": "credit", "lastFour": "4821", "balancePaise": 0 }
        """#)
        #expect(throws: MappingError(field: "kind", value: "credit")) { try dto.toDomain() }
    }

    @Test func transactionPage() throws {
        let dto = try decode(TransactionPageDTO.self, """
        { "items": [ { "id": "t1", "reference": "KSH-8F3A21", "accountId": "a1",
                       "direction": "sent", "amountPaise": 50000, "counterparty": \(amitJSON),
                       "note": "dinner", "createdAt": "2026-12-01T19:30:00Z" } ],
          "nextCursor": null }
        """)
        let page = try dto.toDomain()
        let transaction = try #require(page.transactions.first)
        #expect(transaction.direction == .sent)
        #expect(transaction.amount == Money(paise: 50_000))
        #expect(transaction.counterparty.name == "Amit")
        #expect(page.nextCursor == nil)
    }

    @Test func paymentRequest() throws {
        let dto = try decode(PaymentRequestDTO.self, """
        { "id": "r1", "direction": "incoming", "counterparty": \(amitJSON), "amountPaise": 120000,
          "note": null, "status": "declined", "createdAt": "2026-12-01T19:30:00Z" }
        """)
        let request = try dto.toDomain()
        #expect(request.direction == .incoming)
        #expect(request.status == .declined)
    }

    @Test func personActivity() throws {
        let dto = try decode(PersonActivityDTO.self, """
        { "type": "request",
          "request": { "id": "r1", "direction": "outgoing", "counterparty": \(amitJSON), "amountPaise": 100,
                       "note": null, "status": "pending", "createdAt": "2026-12-01T19:30:00Z" } }
        """)
        guard case .request(let request) = try dto.toDomain() else {
            Issue.record("Expected a request")
            return
        }
        #expect(request.status == .pending)
    }

    @Test func transferBodyFromDraft() throws {
        let amit = Person(id: "p2", name: "Amit", handle: "amit")
        let draft = try TransferDraft(fromAccountID: "a1", payee: amit, amount: Money(paise: 50_000), note: "dinner")
        let body = TransferBodyDTO(draft)
        #expect(body.fromAccountId == "a1")
        #expect(body.payeeId == "p2")
        #expect(body.amountPaise == 50_000)
        #expect(body.note == "dinner")
    }
}
