/// Someone you can pay: one of your payees.
public struct Person: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    /// Without the `@`, e.g. `"amit"`. Only people who are on Kosh have one;
    /// a payee added by account number doesn't.
    public let handle: String?
    /// Where their money goes. Set for every payee you added.
    public let account: PayeeAccount?

    public init(id: String, name: String, handle: String? = nil, account: PayeeAccount? = nil) {
        self.id = id
        self.name = name
        self.handle = handle
        self.account = account
    }
}

/// A payee's bank account as the app sees it. Like `Account`, only the last
/// four digits: the full number is sent once, when the payee is added.
public struct PayeeAccount: Hashable, Sendable {
    public let lastFour: String
    /// e.g. `"HDFC0001234"`.
    public let ifsc: String

    public init(lastFour: String, ifsc: String) {
        self.lastFour = lastFour
        self.ifsc = ifsc
    }
}

extension Person {
    /// One line under the name: "A/c •••• 1234 · HDFC0001234", or "@amit"
    /// for someone known only by handle.
    public var detail: String {
        if let account { return "A/c •••• \(account.lastFour) · \(account.ifsc)" }
        if let handle { return "@\(handle)" }
        return ""
    }
}
