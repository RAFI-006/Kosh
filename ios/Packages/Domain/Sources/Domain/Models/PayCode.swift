import Foundation

/// What a Kosh QR code holds: `kosh://pay?handle=amit`, optionally with
/// `&amount=25000` in paise. Only the handle is trusted to pick a person;
/// the app still looks them up and shows a review screen before paying.
public struct PayCode: Equatable, Sendable {
    public let handle: String
    public let amount: Money?

    public init(handle: String, amount: Money? = nil) {
        self.handle = handle
        self.amount = amount
    }

    /// The text to draw as a QR code.
    public var url: URL {
        var components = URLComponents()
        components.scheme = "kosh"
        components.host = "pay"
        components.queryItems = [URLQueryItem(name: "handle", value: handle)]
        if let amount { components.queryItems?.append(URLQueryItem(name: "amount", value: String(amount.paise))) }
        return components.url!
    }

    /// Reads a scanned code. Returns `nil` for anything that isn't a valid
    /// Kosh code: other links, missing or odd handles, bad amounts.
    public init?(scanned text: String) {
        guard let components = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              components.scheme?.lowercased() == "kosh",
              components.host?.lowercased() == "pay",
              let rawHandle = components.queryItems?.first(where: { $0.name == "handle" })?.value
        else { return nil }

        let handle = rawHandle.lowercased()
        let allowed = CharacterSet.lowercaseLetters.union(.decimalDigits).union(CharacterSet(charactersIn: "._"))
        guard (1...30).contains(handle.count),
              handle.unicodeScalars.allSatisfy({ $0.isASCII && allowed.contains($0) })
        else { return nil }

        var amount: Money?
        if let rawAmount = components.queryItems?.first(where: { $0.name == "amount" })?.value {
            guard let paise = Int64(rawAmount), paise > 0 else { return nil }
            amount = Money(paise: paise)
        }
        self.init(handle: handle, amount: amount)
    }
}
