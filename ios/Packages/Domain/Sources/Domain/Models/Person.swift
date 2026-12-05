/// Someone you can pay or request money from.
public struct Person: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    /// Without the `@`, e.g. `"amit"`.
    public let handle: String

    public init(id: String, name: String, handle: String) {
        self.id = id
        self.name = name
        self.handle = handle
    }
}
