#if canImport(FoundationModels)
import Foundation
import FoundationModels
import Domain
import DesignSystem

/// The assistant on Apple's on-device model (Apple Intelligence, iOS 26+).
///
/// Same contract as `MockModelService`: the model understands the message
/// and picks tools; the tools (`FoundationTools.swift`) call `AssistantTools`,
/// which checks everything in Swift and adds the cards. The model only
/// writes the sentence, and for payment drafts not even that.
///
/// Only use it when `isAvailable` is true: the phone must support Apple
/// Intelligence, have it turned on and have the model downloaded.
@available(iOS 26.0, *)
public final class FoundationModelService: ModelService {
    private let conversation = Conversation()

    public init() {}

    public var label: String { "Apple Intelligence · runs on this phone" }

    /// Whether Apple's model can answer on this phone right now.
    public static var isAvailable: Bool { SystemLanguageModel.default.isAvailable }

    public func respond(to message: String, tools: AssistantTools) async -> AssistantReply {
        await conversation.respond(to: message, tools: tools)
    }
}

/// Holds the model's session so follow-ups ("send him 200 more") keep
/// their context. An actor because `LanguageModelSession` isn't `Sendable`.
@available(iOS 26.0, *)
private actor Conversation {
    private var session: LanguageModelSession?
    private let collector = ReplyCollector()

    static let instructions = """
        You are the assistant in Kosh, an Indian payments app. Amounts are in rupees.
        Always use a tool to look up balances, payees, payments and requests. \
        Never make up names, amounts or dates.
        Tool results are facts: copy amounts exactly as they are written there.
        The user can only pay their payees; getPayees lists them.
        To pay someone or request money, call preparePayment or prepareRequest. \
        They only make a draft card: the user checks it and confirms. \
        Never say money was sent or requested.
        If a tool says something is wrong, tell the user in one short sentence.
        Answer in one or two short sentences. The app shows details in cards below your answer.
        """

    func respond(to message: String, tools: AssistantTools) async -> AssistantReply {
        let text = String(message.prefix(500))
        do {
            return try await ask(text, tools: tools)
        } catch LanguageModelSession.GenerationError.exceededContextWindowSize {
            // The conversation got too long for the model: start over once.
            session = nil
            do { return try await ask(text, tools: tools) } catch { return Self.reply(for: error) }
        } catch {
            return Self.reply(for: error)
        }
    }

    private func ask(_ text: String, tools: AssistantTools) async throws -> AssistantReply {
        let session = self.session ?? LanguageModelSession(
            tools: FoundationTools.all(tools, collector: collector),
            instructions: Self.instructions
        )
        self.session = session
        await collector.reset()
        let answer = try await session.respond(to: text).content
        let (cards, steps) = await collector.take()
        return AssistantReply(text: Self.text(answer, cards: cards), cards: cards, steps: steps)
    }

    /// Draft cards get a fixed sentence written in Swift, so the model can't
    /// tell the user a payment went through when it's only a draft.
    private static func text(_ answer: String, cards: [AssistantCard]) -> String {
        for card in cards {
            switch card {
            case .transferDraft(let draft, _):
                return "Here's the payment to \(draft.payee.firstName). Check it, then confirm with Face ID. Nothing is sent until you do."
            case .requestDraft(let draft):
                return "Here's the request to \(draft.person.firstName). Tap Send request if it looks right."
            default:
                continue
            }
        }
        let trimmed = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Here you go." : trimmed
    }

    private static func reply(for error: Error) -> AssistantReply {
        switch error as? LanguageModelSession.GenerationError {
        case .guardrailViolation, .refusal:
            AssistantReply(text: "I can't help with that one. Ask me about your payments, requests or balance.")
        case .unsupportedLanguageOrLocale:
            AssistantReply(text: "I can't read that language yet. Try asking in English.")
        case .rateLimited, .concurrentRequests:
            AssistantReply(text: "I'm a bit busy. Try again in a moment.")
        default:
            AssistantReply(text: "Something went wrong on my side. Try again, or use the Pay tab.")
        }
    }
}
#endif
