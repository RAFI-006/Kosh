import Foundation
import Domain

/// Something the assistant shows besides text. Every card holds values a
/// tool loaded or checked in Swift, never numbers the model wrote, so the
/// model can't invent a balance or a payee.
public enum AssistantCard: Equatable, Sendable {
    /// Ready to send after the user taps and passes Face ID.
    case transferDraft(TransferDraft, from: Account)
    /// Ready to send after the user taps.
    case requestDraft(RequestDraft)
    case accounts([Account])
    /// Your payees: the people you can pay.
    case payees([Person])
    case transactions(title: String, [Transaction])
    case summary(SpendingSummary)
    /// Requests still waiting on an answer.
    case requests([PaymentRequest])
    /// A button that opens a screen.
    case openScreen(AppScreen)
}

/// Screens the assistant can offer to open (`openScreen` tool).
public enum AppScreen: String, CaseIterable, Sendable {
    case transactions
    case requests
    case qr
    case insights
    case settings

    public var title: String {
        switch self {
        case .transactions: "Transactions"
        case .requests: "Requests"
        case .qr: "Scan QR"
        case .insights: "Insights"
        case .settings: "Settings"
        }
    }
}

/// What came back for one message.
public struct AssistantReply: Equatable, Sendable {
    public let text: String
    public let cards: [AssistantCard]
    /// Tools used, in order, for the "Steps" line, e.g. `["findPerson", "prepareTransfer"]`.
    public let steps: [String]

    public init(text: String, cards: [AssistantCard] = [], steps: [String] = []) {
        self.text = text
        self.cards = cards
        self.steps = steps
    }
}
