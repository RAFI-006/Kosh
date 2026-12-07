import Foundation

/// A payee the user is adding: name, account number and IFSC, checked.
///
/// Built only through `init`, which throws `PayeeError` for the first field
/// that's wrong, so a `NewPayee` that exists is always valid. The bank
/// still checks the account is real.
public struct NewPayee: Equatable, Sendable {
    public let name: String
    /// Digits only.
    public let accountNumber: String
    /// Upper case, e.g. `"HDFC0001234"`.
    public let ifsc: String

    public init(name: String, accountNumber: String, confirmAccountNumber: String, ifsc: String) throws(PayeeError) {
        if let error = PayeeRules.nameError(name)
            ?? PayeeRules.accountNumberError(accountNumber)
            ?? PayeeRules.confirmError(accountNumber, confirmAccountNumber)
            ?? PayeeRules.ifscError(ifsc) {
            throw error
        }
        self.name = PayeeRules.cleanName(name)
        self.accountNumber = PayeeRules.digits(accountNumber)
        self.ifsc = PayeeRules.cleanIFSC(ifsc)
    }
}

/// What's wrong with a payee's details, in words safe to show.
public enum PayeeError: Error, Equatable, Sendable {
    case nameInvalid
    case accountNumberInvalid
    case accountNumbersDontMatch
    case ifscInvalid

    public var message: String {
        switch self {
        case .nameInvalid: "Enter the name on their bank account, 2 to 50 letters."
        case .accountNumberInvalid: "Account numbers are 9 to 18 digits."
        case .accountNumbersDontMatch: "The account numbers don't match."
        case .ifscInvalid: "IFSC is 11 characters, like HDFC0001234."
        }
    }
}

/// The checks behind `NewPayee`, one per field, so a form can show each
/// error next to its field.
public enum PayeeRules {
    public static let nameLength = 2...50
    public static let accountNumberLength = 9...18

    public static func nameError(_ name: String) -> PayeeError? {
        let name = cleanName(name)
        let allowed = CharacterSet.letters.union(CharacterSet(charactersIn: " .'-"))
        guard nameLength.contains(name.count),
              name.unicodeScalars.allSatisfy(allowed.contains),
              name.contains(where: \.isLetter)
        else { return .nameInvalid }
        return nil
    }

    public static func accountNumberError(_ number: String) -> PayeeError? {
        let compact = number.filter { !$0.isWhitespace }
        guard compact.allSatisfy(\.isASCIIDigit), accountNumberLength.contains(compact.count) else {
            return .accountNumberInvalid
        }
        return nil
    }

    public static func confirmError(_ number: String, _ confirm: String) -> PayeeError? {
        digits(number) == digits(confirm) ? nil : .accountNumbersDontMatch
    }

    /// 4 letters (the bank), a 0, then 6 letters or digits (the branch).
    public static func ifscError(_ ifsc: String) -> PayeeError? {
        let code = Array(cleanIFSC(ifsc))
        guard code.count == 11,
              code[0..<4].allSatisfy({ $0.isASCII && $0.isUppercase }),
              code[4] == "0",
              code[5...].allSatisfy({ $0.isASCIIDigit || ($0.isASCII && $0.isUppercase) })
        else { return .ifscInvalid }
        return nil
    }

    static func cleanName(_ name: String) -> String {
        name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    static func digits(_ number: String) -> String {
        number.filter { !$0.isWhitespace }
    }

    static func cleanIFSC(_ ifsc: String) -> String {
        ifsc.trimmingCharacters(in: .whitespaces).uppercased()
    }
}

private extension Character {
    var isASCIIDigit: Bool { isASCII && isNumber }
}
