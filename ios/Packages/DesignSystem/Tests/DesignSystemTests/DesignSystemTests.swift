import Testing
@testable import DesignSystem

struct KoshMoneyTests {
    @Test(arguments: [
        (0, "0"),
        (999, "999"),
        (1_000, "1,000"),
        (12_345, "12,345"),
        (1_24_560, "1,24,560"),
        (12_34_56_789, "12,34,56,789"),
    ] as [(UInt64, String)])
    func groupsTheIndianWay(value: UInt64, expected: String) {
        #expect(KoshMoney.groupIndian(value) == expected)
    }

    @Test func formatsPaise() {
        #expect(KoshMoney.string(paise: 12_456_050) == "₹ 1,24,560.50")
        #expect(KoshMoney.string(paise: 5) == "₹ 0.05")
        #expect(KoshMoney.string(paise: -35_000) == "-₹ 350.00")
    }

    @Test func plusOnlyForMoneyIn() {
        #expect(KoshMoney.string(paise: 50_000, sign: .plusIfPositive) == "+₹ 500.00")
        #expect(KoshMoney.string(paise: -50_000, sign: .plusIfPositive) == "-₹ 500.00")
        #expect(KoshMoney.string(paise: 0, sign: .plusIfPositive) == "₹ 0.00")
    }

    @Test func speaksInWords() {
        #expect(KoshMoney.spoken(paise: 12_456_000) == "1,24,560 rupees")
        #expect(KoshMoney.spoken(paise: 12_456_005) == "1,24,560 rupees and 5 paise")
    }
}

struct InitialsAvatarTests {
    @Test func initials() {
        #expect(InitialsAvatar.initials(of: "Amit Shah") == "AS")
        #expect(InitialsAvatar.initials(of: "priya") == "P")
        #expect(InitialsAvatar.initials(of: "Rahul Kumar Verma") == "RK")
    }

    @Test func sameNameSameColour() {
        #expect(InitialsAvatar.stableIndex(for: "Amit Shah", count: 5) == InitialsAvatar.stableIndex(for: "Amit Shah", count: 5))
    }
}
