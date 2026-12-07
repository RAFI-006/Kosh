import Foundation

/// The language model behind the assistant. Swappable: `FoundationModelService`
/// (Apple's on-device model) where the phone has it, `MockModelService`
/// otherwise and in tests. Either way it only reads
/// data through `AssistantTools` and can only *prepare* payments.
public protocol ModelService: Sendable {
    /// Shown under answers, e.g. "Demo model · on device".
    var label: String { get }
    func respond(to message: String, tools: AssistantTools) async -> AssistantReply
}
