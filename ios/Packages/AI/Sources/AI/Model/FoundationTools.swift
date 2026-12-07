#if canImport(FoundationModels)
import Foundation
import FoundationModels
import Domain

/// Collects the cards and steps the tools produce while the model answers
/// one message. The reply's cards come only from here, never from the
/// model's words.
actor ReplyCollector {
    private var cards: [AssistantCard] = []
    private var steps: [String] = []

    func reset() {
        cards = []
        steps = []
    }

    func add(_ steps: [String], card: AssistantCard? = nil) {
        self.steps += steps
        if let card { cards.append(card) }
    }

    func take() -> ([AssistantCard], [String]) {
        defer { reset() }
        return (cards, steps)
    }
}

/// The tools Apple's model sees. Each is a thin wrapper: it calls
/// `AssistantTools` (Swift checks everything), puts a card in the
/// collector, and tells the model in words what happened. None moves money.
///
/// Few tools on purpose: every tool's description uses part of the small
/// model's context window.
@available(iOS 26.0, *)
enum FoundationTools {
    static func all(_ tools: AssistantTools, collector: ReplyCollector) -> [any Tool] {
        [
            BalanceTool(tools: tools, collector: collector),
            PayeesTool(tools: tools, collector: collector),
            PaymentsTool(tools: tools, collector: collector),
            RequestsTool(tools: tools, collector: collector),
            SummaryTool(tools: tools, collector: collector),
            PreparePaymentTool(tools: tools, collector: collector),
            PrepareRequestTool(tools: tools, collector: collector),
            OpenScreenTool(tools: tools, collector: collector),
        ]
    }

    static func money(_ money: Money) -> String { MockModelService.money(money) }

    /// "500", "₹1,200", "2.5k", "Rs 300" → money. The model is asked for
    /// digits, but this is Swift's check, not the model's.
    static func amount(_ raw: String) -> Money? {
        var text = raw.lowercased()
        for junk in ["₹", "rs.", "rs", "inr", "rupees", " "] {
            text = text.replacingOccurrences(of: junk, with: "")
        }
        let thousands = text.hasSuffix("k")
        if thousands { text.removeLast() }
        return MockModelService.parseAmount(text, thousands: thousands)
    }
}

// MARK: - Shared argument types

@available(iOS 26.0, *)
@Generable
enum PeriodChoice: String {
    case today, thisWeek, thisMonth, lastMonth

    var period: Period {
        switch self {
        case .today: .today
        case .thisWeek: .thisWeek
        case .thisMonth: .thisMonth
        case .lastMonth: .lastMonth
        }
    }
}

// MARK: - Read-only tools

@available(iOS 26.0, *)
struct BalanceTool: Tool {
    let name = "getBalances"
    let description = "Get the user's bank accounts and their balances."
    let tools: AssistantTools
    let collector: ReplyCollector

    @Generable
    struct Arguments {}

    func call(arguments: Arguments) async throws -> String {
        do {
            let accounts = try await tools.accounts()
            await collector.add(["getAccounts"], card: .accounts(accounts))
            let total = Money(paise: accounts.reduce(0) { $0 + $1.balance.paise })
            let each = accounts.map { "\($0.name): \(FoundationTools.money($0.balance))" }.joined(separator: "; ")
            return "Total \(FoundationTools.money(total)) across \(accounts.count) accounts. \(each)."
        } catch {
            await collector.add(["getAccounts"])
            return error.message
        }
    }
}

@available(iOS 26.0, *)
struct PayeesTool: Tool {
    let name = "getPayees"
    let description = "List the user's payees: the only people they can pay. Use for 'show my payees' or 'who can I pay'."
    let tools: AssistantTools
    let collector: ReplyCollector

    @Generable
    struct Arguments {}

    func call(arguments: Arguments) async throws -> String {
        do {
            let payees = try await tools.payees()
            guard !payees.isEmpty else {
                await collector.add(["getPayees"])
                return "The user has no payees yet. They can add one from the Pay tab."
            }
            await collector.add(["getPayees"], card: .payees(payees))
            let each = payees.map { "\($0.name) (\($0.detail))" }.joined(separator: "; ")
            return "\(payees.count) payees: \(each)."
        } catch {
            await collector.add(["getPayees"])
            return error.message
        }
    }
}

@available(iOS 26.0, *)
struct PaymentsTool: Tool {
    let name = "searchPayments"
    let description = "Find past payments with one person, and how much in total. Use for questions like 'how much did I pay Priya this month' or 'show payments with Amit'."
    let tools: AssistantTools
    let collector: ReplyCollector

    @Generable
    struct Arguments {
        @Guide(description: "The person's name or @handle, as the user wrote it")
        var person: String
        @Guide(description: "sent: the user paid them. received: they paid the user. both: either way.")
        var direction: Direction
        @Guide(description: "Time period. Leave empty for all time.")
        var period: PeriodChoice?
    }

    @Generable
    enum Direction: String { case sent, received, both }

    func call(arguments: Arguments) async throws -> String {
        let steps = ["findPerson", "searchTransactions"]
        do {
            let person = try await tools.person(named: arguments.person)
            let direction: Transaction.Direction? = switch arguments.direction {
            case .sent: .sent
            case .received: .received
            case .both: nil
            }
            let interval = arguments.period?.period.interval(now: tools.now(), calendar: tools.calendar)
            let found = try await tools.transactions(with: person, direction: direction, in: interval)
            let when = arguments.period?.period.title ?? "ever"
            guard !found.isEmpty else {
                await collector.add(steps)
                return "No payments with \(person.name) \(when)."
            }
            await collector.add(steps, card: .transactions(title: "With \(person.firstName)", Array(found.prefix(10))))
            let sent = Money(paise: found.filter { $0.direction == .sent }.reduce(0) { $0 + $1.amount.paise })
            let received = Money(paise: found.filter { $0.direction == .received }.reduce(0) { $0 + $1.amount.paise })
            return "\(found.count) payments with \(person.name) \(when). The user paid them \(FoundationTools.money(sent)) in total; they paid the user \(FoundationTools.money(received)) in total."
        } catch {
            await collector.add(steps)
            return error.message
        }
    }
}

@available(iOS 26.0, *)
struct RequestsTool: Tool {
    let name = "getPendingRequests"
    let description = "Money requests still waiting. owedToMe: who still owes the user. iOwe: what the user still owes others."
    let tools: AssistantTools
    let collector: ReplyCollector

    @Generable
    struct Arguments {
        var which: Which
    }

    @Generable
    enum Which: String { case owedToMe, iOwe }

    func call(arguments: Arguments) async throws -> String {
        do {
            let direction: PaymentRequest.Direction = arguments.which == .owedToMe ? .outgoing : .incoming
            let requests = try await tools.pendingRequests(direction)
            guard !requests.isEmpty else {
                await collector.add(["getRequests"])
                return direction == .outgoing ? "No one owes the user anything." : "The user doesn't owe anyone."
            }
            await collector.add(["getRequests"], card: .requests(requests))
            let total = Money(paise: requests.reduce(0) { $0 + $1.amount.paise })
            let each = requests.map { "\($0.counterparty.name) \(FoundationTools.money($0.amount))" }.joined(separator: ", ")
            return "\(requests.count) pending, \(FoundationTools.money(total)) in total: \(each)."
        } catch {
            await collector.add(["getRequests"])
            return error.message
        }
    }
}

@available(iOS 26.0, *)
struct SummaryTool: Tool {
    let name = "spendingSummary"
    let description = "Total money sent and received in a period, and who got the most. Use for 'where did my money go'."
    let tools: AssistantTools
    let collector: ReplyCollector

    @Generable
    struct Arguments {
        var period: PeriodChoice
    }

    func call(arguments: Arguments) async throws -> String {
        let period = arguments.period.period
        do {
            let summary = try await tools.spendingSummary(for: period)
            guard summary.transactionCount > 0 else {
                await collector.add(["spendingSummary"])
                return "No money moved \(period.title)."
            }
            await collector.add(["spendingSummary"], card: .summary(summary))
            var text = "\(period.title): sent \(FoundationTools.money(summary.totalSent)), received \(FoundationTools.money(summary.totalReceived))."
            if let top = summary.byPerson.first, top.sent > .zero {
                text += " Most went to \(top.person.name): \(FoundationTools.money(top.sent))."
            }
            return text
        } catch {
            await collector.add(["spendingSummary"])
            return error.message
        }
    }
}

// MARK: - Draft tools

@available(iOS 26.0, *)
struct PreparePaymentTool: Tool {
    let name = "preparePayment"
    let description = "Prepare a payment from the user to someone. Only makes a draft the user must confirm with Face ID."
    let tools: AssistantTools
    let collector: ReplyCollector

    @Generable
    struct Arguments {
        @Guide(description: "Who to pay: name or @handle, as the user wrote it")
        var person: String
        @Guide(description: "Amount in rupees, digits only, like 500 or 1250.50. Empty if the user gave no amount.")
        var amount: String?
        @Guide(description: "What it's for, in the user's words, if they said")
        var note: String?
    }

    func call(arguments: Arguments) async throws -> String {
        let steps = ["findPerson", "getAccounts", "prepareTransfer"]
        let amount = arguments.amount.flatMap(FoundationTools.amount)
        if let raw = arguments.amount, !raw.isEmpty, amount == nil {
            await collector.add(steps)
            return AssistantToolError.invalidAmount.message
        }
        let intent = PaymentIntent(kind: .pay, personName: arguments.person, amount: amount, note: arguments.note)
        do {
            let (draft, from) = try await tools.prepareTransfer(intent)
            await collector.add(steps, card: .transferDraft(draft, from: from))
            return "Draft ready: \(FoundationTools.money(draft.amount)) to \(draft.payee.name). Not sent; the user must confirm it."
        } catch {
            await collector.add(steps)
            return error.message
        }
    }
}

@available(iOS 26.0, *)
struct PrepareRequestTool: Tool {
    let name = "prepareRequest"
    let description = "Prepare a request asking someone to pay the user. Only makes a draft the user must tap to send."
    let tools: AssistantTools
    let collector: ReplyCollector

    @Generable
    struct Arguments {
        @Guide(description: "Who to ask: name or @handle, as the user wrote it")
        var person: String
        @Guide(description: "Amount in rupees, digits only, like 500 or 1250.50. Empty if the user gave no amount.")
        var amount: String?
        @Guide(description: "What it's for, in the user's words, if they said")
        var note: String?
    }

    func call(arguments: Arguments) async throws -> String {
        let steps = ["findPerson", "prepareRequest"]
        let amount = arguments.amount.flatMap(FoundationTools.amount)
        if let raw = arguments.amount, !raw.isEmpty, amount == nil {
            await collector.add(steps)
            return AssistantToolError.invalidAmount.message
        }
        let intent = PaymentIntent(kind: .request, personName: arguments.person, amount: amount, note: arguments.note)
        do {
            let draft = try await tools.prepareRequest(intent)
            await collector.add(steps, card: .requestDraft(draft))
            return "Draft ready: ask \(draft.person.name) for \(FoundationTools.money(draft.amount)). Not sent; the user must tap Send."
        } catch {
            await collector.add(steps)
            return error.message
        }
    }
}

// MARK: - Navigation

@available(iOS 26.0, *)
struct OpenScreenTool: Tool {
    let name = "openScreen"
    let description = "Show a button that opens a screen of the app."
    let tools: AssistantTools
    let collector: ReplyCollector

    @Generable
    struct Arguments {
        var screen: Screen
    }

    @Generable
    enum Screen: String { case transactions, requests, qr, insights, settings }

    func call(arguments: Arguments) async throws -> String {
        guard let screen = AppScreen(rawValue: arguments.screen.rawValue) else { return "No such screen." }
        await collector.add(["openScreen"], card: .openScreen(screen))
        return "A button to open \(screen.title) is shown."
    }
}

@available(iOS 26.0, *)
private extension Error {
    /// Tool errors in words the model can pass on.
    var message: String {
        (self as? AssistantToolError)?.message ?? AssistantToolError.unavailable.message
    }
}
#endif
