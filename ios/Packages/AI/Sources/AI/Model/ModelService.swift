import Foundation

/// The language model behind the assistant. Swappable: `MockModelService`
/// now, Apple's on-device Foundation Models later. Either way it only reads
/// data through `AssistantTools` and can only *prepare* payments.
public protocol ModelService: Sendable {
    /// Shown under answers, e.g. "Demo model · on device".
    var label: String { get }
    func respond(to message: String, tools: AssistantTools) async -> AssistantReply
}
