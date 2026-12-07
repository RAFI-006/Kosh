import Foundation
import Domain
import DesignSystem

/// A stand-in for the on-device model: fixed patterns instead of a neural
/// network, but the same contract. It reads only through `AssistantTools`
/// and can only prepare drafts, so swapping in a real model changes how
/// well it understands, not what it's allowed to do.
///
/// Understands, for example:
/// - "Send Amit 500 for dinner", "Pay 1,200 to @priya"
/// - "Request 1,200 from Rahul for movie tickets", "Ask Priya for 300"
/// - "How much did I pay Priya this month?", "How much did Amit send me?"
/// - "Who still owes me?", "What do I owe?"
/// - "Where did my money go last month?", "What's my balance?"
/// - "Show transactions with Amit", "Open requests"
/// - "Show my payees", "Who can I pay?"
public struct MockModelService: ModelService {
    public init() {}

    public var label: String { "Demo model · runs on this phone" }

    public func respond(to message: String, tools: AssistantTools) async -> AssistantReply {
        let text = message
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: ".!?"))
        do throws(AssistantToolError) {
            if let intent = Self.paymentIntent(in: text) {
                return try await prepare(intent, tools: tools)
            }
            if let person = Self.capture(Patterns.paidTo, in: text, "who") {
                return try await paid(person, direction: .sent, period: .mentioned(in: text), tools: tools)
            }
            if let person = Self.capture(Patterns.paidMe, in: text, "who") {
                return try await paid(person, direction: .received, period: .mentioned(in: text), tools: tools)
            }
            if let person = Self.capture(Patterns.historyWith, in: text, "who") {
                return try await history(with: person, tools: tools)
            }
            let lower = text.lowercased()
            if lower.contains("payee") || lower.contains("who can i pay") || lower.contains("who can i send") {
                return try await payees(tools: tools)
            }
            if lower.contains("owe me") || lower.contains("owes me") {
                return try await pending(.outgoing, tools: tools)
            }
            if lower.contains("i owe") || lower.contains("do i owe") {
                return try await pending(.incoming, tools: tools)
            }
            if lower.contains("money go") || lower.contains("spend") || lower.contains("spent") || lower.contains("summary") {
                return try await summary(.mentioned(in: text), tools: tools)
            }
            if lower.contains("balance") || lower.contains("how much do i have") || lower.contains("how much money") {
                return try await balances(tools: tools)
            }
            if let word = Self.capture(Patterns.open, in: text, "screen"), let screen = tools.screen(named: word) {
                return AssistantReply(text: "Here you go.", cards: [.openScreen(screen)], steps: ["openScreen"])
            }
        } catch {
            return AssistantReply(text: error.message)
        }
        return Self.help
    }

    // MARK: - Answers

    private func prepare(_ intent: PaymentIntent, tools: AssistantTools) async throws(AssistantToolError) -> AssistantReply {
        switch intent.kind {
        case .pay:
            let (draft, from) = try await tools.prepareTransfer(intent)
            return AssistantReply(
                text: "Here's the payment to \(draft.payee.firstName). Check it, then confirm with Face ID. Nothing is sent until you do.",
                cards: [.transferDraft(draft, from: from)],
                steps: ["findPerson", "getAccounts", "prepareTransfer"]
            )
        case .request:
            let draft = try await tools.prepareRequest(intent)
            return AssistantReply(
                text: "Here's the request to \(draft.person.firstName). Tap Send request if it looks right.",
                cards: [.requestDraft(draft)],
                steps: ["findPerson", "prepareRequest"]
            )
        }
    }

    private func paid(_ name: String, direction: Transaction.Direction, period: Period, tools: AssistantTools) async throws(AssistantToolError) -> AssistantReply {
        let person = try await tools.person(named: name)
        let interval = period.interval(now: tools.now(), calendar: tools.calendar)
        let found = try await tools.transactions(with: person, direction: direction, in: interval)
        let total = Money(paise: found.reduce(0) { $0 + $1.amount.paise })
        let steps = ["findPerson", "searchTransactions"]
        guard !found.isEmpty else {
            let text = direction == .sent
                ? "You haven't paid \(person.firstName) anything \(period.title)."
                : "\(person.firstName) hasn't paid you anything \(period.title)."
            return AssistantReply(text: text, steps: steps)
        }
        let times = found.count == 1 ? "once" : "\(found.count) times"
        let text = direction == .sent
            ? "You paid \(person.firstName) \(Self.money(total)) \(period.title), \(times)."
            : "\(person.firstName) paid you \(Self.money(total)) \(period.title), \(times)."
        return AssistantReply(
            text: text,
            cards: [.transactions(title: direction == .sent ? "Paid to \(person.firstName)" : "From \(person.firstName)", found)],
            steps: steps
        )
    }

    private func history(with name: String, tools: AssistantTools) async throws(AssistantToolError) -> AssistantReply {
        let person = try await tools.person(named: name)
        let found = try await tools.transactions(with: person)
        guard !found.isEmpty else {
            return AssistantReply(text: "You and \(person.firstName) haven't sent each other money yet.", steps: ["findPerson", "searchTransactions"])
        }
        return AssistantReply(
            text: "Your last \(min(found.count, 5)) with \(person.firstName):",
            cards: [.transactions(title: "With \(person.firstName)", Array(found.prefix(5)))],
            steps: ["findPerson", "searchTransactions"]
        )
    }

    private func pending(_ direction: PaymentRequest.Direction, tools: AssistantTools) async throws(AssistantToolError) -> AssistantReply {
        let requests = try await tools.pendingRequests(direction)
        let total = Money(paise: requests.reduce(0) { $0 + $1.amount.paise })
        guard !requests.isEmpty else {
            let text = direction == .outgoing ? "No one owes you anything right now." : "You don't owe anyone right now."
            return AssistantReply(text: text, steps: ["getRequests"])
        }
        let names = requests.map(\.counterparty.firstName).joined(separator: ", ")
        let text = direction == .outgoing
            ? "\(names) still owe\(requests.count == 1 ? "s" : "") you \(Self.money(total)) in total."
            : "You have \(requests.count) request\(requests.count == 1 ? "" : "s") to answer, \(Self.money(total)) in total."
        return AssistantReply(text: text, cards: [.requests(requests)], steps: ["getRequests"])
    }

    private func summary(_ period: Period, tools: AssistantTools) async throws(AssistantToolError) -> AssistantReply {
        let summary = try await tools.spendingSummary(for: period)
        guard summary.transactionCount > 0 else {
            return AssistantReply(text: "No money moved \(period.title).", steps: ["spendingSummary"])
        }
        var text = "You sent \(Self.money(summary.totalSent)) and received \(Self.money(summary.totalReceived)) \(period.title)."
        if let top = summary.byPerson.first, top.sent > .zero {
            text += " Most went to \(top.person.firstName): \(Self.money(top.sent))."
        }
        return AssistantReply(text: text, cards: [.summary(summary)], steps: ["spendingSummary"])
    }

    private func balances(tools: AssistantTools) async throws(AssistantToolError) -> AssistantReply {
        let accounts = try await tools.accounts()
        let total = Money(paise: accounts.reduce(0) { $0 + $1.balance.paise })
        return AssistantReply(
            text: "You have \(Self.money(total)) across \(accounts.count) account\(accounts.count == 1 ? "" : "s").",
            cards: [.accounts(accounts)],
            steps: ["getAccounts"]
        )
    }

    private func payees(tools: AssistantTools) async throws(AssistantToolError) -> AssistantReply {
        let payees = try await tools.payees()
        guard !payees.isEmpty else {
            return AssistantReply(text: "You haven't added any payees yet. Add one from the Pay tab.", steps: ["getPayees"])
        }
        let count = payees.count == 1 ? "1 payee" : "\(payees.count) payees"
        return AssistantReply(
            text: "You have \(count). Tap one to pay them.",
            cards: [.payees(payees)],
            steps: ["getPayees"]
        )
    }

    static let help = AssistantReply(text: """
        I can help with payments and your history. Try:
        • "Send Amit 500 for dinner"
        • "Request 1,200 from Rahul for movie tickets"
        • "How much did I pay Priya this month?"
        • "Who still owes me?"
        • "Show my payees"
        • "Where did my money go last month?"
        """)

    static func money(_ money: Money) -> String { KoshMoney.short(paise: money.paise) }

    // MARK: - Understanding

    /// Built on each use: `Regex` isn't `Sendable`, so it can't be a shared constant.
    enum Patterns {
        static let amount = #"(?:₹|rs\.?|inr)?\s*(?<amt>\d[\d,]*(?:\.\d{1,2})?)\s*(?<k>k)?(?:\s*(?:rs|rupees|inr))?"#
        /// One or two words; the second can't be a joining word like "for".
        static let who = #"@?(?<who>[a-z][a-z.]*(?:\s(?!(?:for|to|from|towards)\b)[a-z]+)?)"#
        static let note = #"(?:\s+(?:for|towards)\s+(?<note>.+))?"#
        static let lead = #"(?:please\s+|can you\s+|could you\s+)?"#

        static var payPersonFirst: Regex<AnyRegexOutput> { regex(lead + #"(?:pay|send|transfer)\s+"# + who + #"\s+"# + amount + note) }
        static var payAmountFirst: Regex<AnyRegexOutput> { regex(lead + #"(?:pay|send|transfer)\s+"# + amount + #"\s+to\s+"# + who + note) }
        static var payNoAmount: Regex<AnyRegexOutput> { regex(lead + #"(?:pay|send money to)\s+"# + who) }
        static var requestAmountFirst: Regex<AnyRegexOutput> { regex(lead + #"(?:request|ask\s+for)\s+"# + amount + #"\s+from\s+"# + who + note) }
        static var requestPersonFirst: Regex<AnyRegexOutput> { regex(lead + #"(?:request|ask)\s+"# + who + #"\s+(?:for\s+)?"# + amount + note) }

        static var paidTo: Regex<AnyRegexOutput> { regex(#"how much (?:did|have) i (?:pay|paid|send|sent|give|given)(?: to)? @?(?<who>[a-z]+).*"#) }
        static var paidMe: Regex<AnyRegexOutput> { regex(#"how much (?:did|has) @?(?<who>[a-z]+) (?:pay|paid|send|sent) me.*"#) }
        static var historyWith: Regex<AnyRegexOutput> { regex(#"(?:show\s+)?(?:me\s+)?(?:my\s+)?(?:transactions|payments|history)\s+with\s+@?(?<who>[a-z]+)"#) }
        static var open: Regex<AnyRegexOutput> { regex(#"(?:open|show|go to|take me to)\s+(?:me\s+)?(?:my\s+|the\s+)?(?<screen>[a-z]+).*"#) }

        static func regex(_ pattern: String) -> Regex<AnyRegexOutput> {
            try! Regex(pattern).ignoresCase()
        }
    }

    /// The structured-output step: words → `PaymentIntent`.
    static func paymentIntent(in text: String) -> PaymentIntent? {
        let tries: [(Regex<AnyRegexOutput>, PaymentIntent.Kind)] = [
            (Patterns.payPersonFirst, .pay), (Patterns.payAmountFirst, .pay),
            (Patterns.requestAmountFirst, .request), (Patterns.requestPersonFirst, .request),
        ]
        for (regex, kind) in tries {
            guard let match = text.wholeMatch(of: regex),
                  let who = match.output["who"]?.substring,
                  let rawAmount = match.output["amt"]?.substring
            else { continue }
            let amount = parseAmount(String(rawAmount), thousands: match.output["k"]?.substring != nil)
            let note = match.output["note"]?.substring.map(String.init)
            return PaymentIntent(kind: kind, personName: String(who), amount: amount ?? Money(paise: 0), note: note)
        }
        if let match = text.wholeMatch(of: Patterns.payNoAmount), let who = match.output["who"]?.substring {
            return PaymentIntent(kind: .pay, personName: String(who), amount: nil, note: nil)
        }
        return nil
    }

    /// "1,200" → ₹1,200; "2.5" with `k` → ₹2,500. `nil` if it's too big to be real.
    static func parseAmount(_ raw: String, thousands: Bool) -> Money? {
        guard let value = Decimal(string: raw.replacingOccurrences(of: ",", with: "")) else { return nil }
        let rupees = thousands ? value * 1000 : value
        let paise = NSDecimalNumber(decimal: rupees * 100).rounding(accordingToBehavior: nil).int64Value
        guard paise <= 1_00_00_000_00 else { return nil }
        return Money(paise: paise)
    }

    static func capture(_ regex: Regex<AnyRegexOutput>, in text: String, _ name: String) -> String? {
        text.wholeMatch(of: regex)?.output[name]?.substring.map(String.init)
    }
}
