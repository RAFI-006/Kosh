import Foundation
import Observation
import AI
import Core
import Domain
import DesignSystem

/// The chat: sends what you type to the model and keeps the answers.
///
/// The model only ever hands back drafts. Money moves here, and only when
/// you tap Confirm on a draft card and pass Face ID, the same rule as the
/// Pay screen.
@MainActor
@Observable
final class AssistantViewModel {
    struct Message: Identifiable, Equatable {
        enum Content: Equatable {
            case user(String)
            case assistant(AssistantReply)
        }

        let id = UUID()
        let content: Content
    }

    /// Where a payment draft card is.
    enum TransferState: Equatable {
        case ready
        case confirming
        case sending
        case sent(Transaction)
        case failed(String)
        case cancelled
    }

    /// Where a request draft card is. No Face ID: no money moves.
    enum RequestState: Equatable {
        case ready
        case sending
        case sent(PaymentRequest)
        case failed(String)
        case cancelled
    }

    static let inputLimit = 200
    static let suggestions = [
        "Send Amit 500 for dinner",
        "Who still owes me?",
        "How much did I pay Priya this month?",
        "Where did my money go last month?",
        "What's my balance?",
    ]

    var input = "" {
        didSet { if input.count > Self.inputLimit { input = String(input.prefix(Self.inputLimit)) } }
    }
    private(set) var messages: [Message] = []
    private(set) var isThinking = false
    private(set) var transferStates: [TransferDraft.ID: TransferState] = [:]
    private(set) var requestStates: [RequestDraft.ID: RequestState] = [:]

    private let model: any ModelService
    private let tools: AssistantTools
    private let sendMoney: SendMoneyUseCase
    private let requestMoney: RequestMoneyUseCase
    private let authenticator: any UserAuthenticator

    init(
        model: any ModelService,
        tools: AssistantTools,
        sendMoney: SendMoneyUseCase,
        requestMoney: RequestMoneyUseCase,
        authenticator: any UserAuthenticator
    ) {
        self.model = model
        self.tools = tools
        self.sendMoney = sendMoney
        self.requestMoney = requestMoney
        self.authenticator = authenticator
    }

    var modelLabel: String { model.label }

    var canSend: Bool {
        !isThinking && !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: - Chat

    func send() async {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard canSend else { return }
        input = ""
        await ask(text)
    }

    /// For the suggestion chips.
    func ask(_ text: String) async {
        guard !isThinking else { return }
        messages.append(Message(content: .user(text)))
        isThinking = true
        let reply = await model.respond(to: text, tools: tools)
        for card in reply.cards {
            switch card {
            case .transferDraft(let draft, _): transferStates[draft.id] = .ready
            case .requestDraft(let draft): requestStates[draft.id] = .ready
            default: break
            }
        }
        messages.append(Message(content: .assistant(reply)))
        isThinking = false
    }

    // MARK: - Payment drafts

    func state(of draft: TransferDraft) -> TransferState {
        transferStates[draft.id] ?? .ready
    }

    /// Face ID first, then the money. A failed send can be retried: the
    /// draft keeps its id, so the backend won't pay twice.
    func confirm(_ draft: TransferDraft) async {
        switch state(of: draft) {
        case .ready, .failed: break
        default: return
        }

        transferStates[draft.id] = .confirming
        let reason = "Send \(KoshMoney.string(paise: draft.amount.paise)) to \(draft.payee.name)"
        switch await authenticator.authenticate(reason: reason) {
        case .approved:
            break
        case .cancelled:
            transferStates[draft.id] = .ready
            return
        case .failed(let message):
            transferStates[draft.id] = .failed(message)
            return
        }

        transferStates[draft.id] = .sending
        do {
            transferStates[draft.id] = .sent(try await sendMoney.execute(draft))
        } catch TransferError.insufficientFunds {
            transferStates[draft.id] = .failed("Not enough balance in this account. Nothing was deducted.")
        } catch TransferError.rejected(let message) {
            transferStates[draft.id] = .failed("\(message) Nothing was deducted.")
        } catch {
            transferStates[draft.id] = .failed("We couldn't confirm the payment. Check your connection and try again. You won't be charged twice.")
        }
    }

    func cancel(_ draft: TransferDraft) {
        switch state(of: draft) {
        case .ready, .failed: transferStates[draft.id] = .cancelled
        default: break
        }
    }

    // MARK: - Request drafts

    func state(of draft: RequestDraft) -> RequestState {
        requestStates[draft.id] ?? .ready
    }

    func send(_ draft: RequestDraft) async {
        switch state(of: draft) {
        case .ready, .failed: break
        default: return
        }
        requestStates[draft.id] = .sending
        do {
            let created = try await requestMoney.execute(from: draft.person, amount: draft.amount, note: draft.note)
            requestStates[draft.id] = .sent(created)
        } catch TransferError.rejected(let message) {
            requestStates[draft.id] = .failed(message)
        } catch {
            requestStates[draft.id] = .failed("We couldn't send the request. Check your connection and try again.")
        }
    }

    func cancel(_ draft: RequestDraft) {
        switch state(of: draft) {
        case .ready, .failed: requestStates[draft.id] = .cancelled
        default: break
        }
    }
}
