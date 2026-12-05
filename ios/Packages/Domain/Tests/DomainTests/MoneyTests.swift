import Testing
@testable import Domain

struct MoneyTests {
    @Test func arithmetic() {
        let a = Money(paise: 1_000)
        let b = Money(paise: 250)
        #expect(a + b == Money(paise: 1_250))
        #expect(a - b == Money(paise: 750))
    }

    @Test func comparison() {
        #expect(Money(paise: 100) < Money(paise: 101))
        #expect(Money.zero < Money(paise: 1))
    }
}

struct TransferDraftTests {
    let amit = Person(id: "p2", name: "Amit", handle: "amit")

    @Test func rejectsZeroAndNegativeAmounts() {
        #expect(throws: DomainError.amountNotPositive) {
            try TransferDraft(fromAccountID: "a1", payee: amit, amount: .zero, note: nil)
        }
        #expect(throws: DomainError.amountNotPositive) {
            try TransferDraft(fromAccountID: "a1", payee: amit, amount: Money(paise: -100), note: nil)
        }
    }

    @Test func cleansNote() throws {
        let trimmed = try TransferDraft(fromAccountID: "a1", payee: amit, amount: Money(paise: 50_000), note: "  dinner \n")
        #expect(trimmed.note == "dinner")
        let blank = try TransferDraft(fromAccountID: "a1", payee: amit, amount: Money(paise: 50_000), note: "   ")
        #expect(blank.note == nil)
    }
}
