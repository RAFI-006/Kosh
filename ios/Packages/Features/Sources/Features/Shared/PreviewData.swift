#if DEBUG
import Foundation
import Domain

/// Small in-memory repositories so feature screens render in Xcode previews.
/// The full fake backend (`MockServer`) lives in KoshData, which Features doesn't import.
enum PreviewData {
    static let amit = Person(id: "p2", name: "Amit Shah", handle: "amit", account: PayeeAccount(lastFour: "7890", ifsc: "HDFC0001234"))
    static let priya = Person(id: "p3", name: "Priya Nair", handle: "priya", account: PayeeAccount(lastFour: "6789", ifsc: "ICIC0004321"))
    static let rahul = Person(id: "p4", name: "Rahul Verma", handle: "rahul", account: PayeeAccount(lastFour: "8901", ifsc: "SBIN0007788"))

    static let accounts = AccountsStub(value: [
        Account(id: "a1", name: "Savings", kind: .savings, lastFour: "4821", balance: Money(paise: 12_550_000)),
        Account(id: "a2", name: "Current", kind: .current, lastFour: "7390", balance: Money(paise: 4_200_000)),
    ])

    private static let history: [(hoursAgo: Double, Transaction.Direction, Int64, Person, String?)] = [
        (2, .sent, 50_000, amit, "Dinner"),
        (5, .received, 120_000, priya, "Concert tickets"),
        (20, .sent, 35_000, rahul, "Chai and samosa"),
        (30, .sent, 80_000, priya, nil),
        (52, .received, 45_000, amit, "Movie"),
        (100, .sent, 95_000, priya, "Groceries"),
    ]

    static let transactions = TransactionsStub(all: history.enumerated().map { index, item in
        Transaction(
            id: "t\(index)", reference: "KSH-00000\(index)", accountID: "a1",
            direction: item.1, amount: Money(paise: item.2), counterparty: item.3,
            note: item.4, date: Date().addingTimeInterval(-Double(item.0) * 3600)
        )
    })

    static let people = PeopleStub(all: [amit, priya, rahul])
    static let payees = PayeesStub()
    static let transfers = TransfersStub()

    struct PeopleStub: PersonRepository {
        let all: [Person]
        func search(query: String) async throws -> [Person] {
            all.filter { $0.name.lowercased().contains(query.lowercased()) || ($0.handle?.contains(query.lowercased()) ?? false) }
        }
        func activity(with personID: Person.ID) async throws -> [PersonActivity] { [] }
    }

    struct PayeesStub: PayeeRepository {
        func payees() async throws -> [Person] { [amit, priya, rahul] }
        func add(_ payee: NewPayee) async throws -> Person {
            Person(id: UUID().uuidString, name: payee.name, account: PayeeAccount(lastFour: String(payee.accountNumber.suffix(4)), ifsc: payee.ifsc))
        }
    }

    struct TransfersStub: TransferRepository {
        func send(_ draft: TransferDraft) async throws -> Transaction {
            Transaction(
                id: draft.id.uuidString, reference: "KSH-PREV01", accountID: draft.fromAccountID,
                direction: .sent, amount: draft.amount, counterparty: draft.payee, note: draft.note, date: Date()
            )
        }
    }

    struct AccountsStub: AccountRepository {
        let value: [Account]
        func accounts() async throws -> [Account] { value }
    }

    /// Pages of three, so "load more" shows in previews too.
    struct TransactionsStub: TransactionRepository {
        let all: [Transaction]
        func transactions(cursor: String?) async throws -> TransactionPage {
            let start = cursor.flatMap(Int.init) ?? 0
            let end = min(start + 3, all.count)
            return TransactionPage(
                transactions: Array(all[start..<end]),
                nextCursor: end < all.count ? String(end) : nil
            )
        }
    }
}
#endif
