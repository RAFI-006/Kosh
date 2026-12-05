public struct Account: Identifiable, Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case savings
        case current
    }

    public let id: String
    public let name: String
    public let kind: Kind
    /// Last four digits only; the full number never reaches the app.
    public let lastFour: String
    public let balance: Money

    public init(id: String, name: String, kind: Kind, lastFour: String, balance: Money) {
        self.id = id
        self.name = name
        self.kind = kind
        self.lastFour = lastFour
        self.balance = balance
    }
}
