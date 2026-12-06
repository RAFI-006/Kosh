import Foundation

/// Formats rupee amounts the Indian way: `₹ 1,24,560.00`.
///
/// Takes whole paise (`Int64`) so DesignSystem does not depend on Domain;
/// pass `money.paise`.
public enum KoshMoney {
    /// Parts of a formatted amount, so the ₹ and paise can be drawn smaller.
    public struct Parts: Equatable, Sendable {
        /// `"-"`, `"+"` or `""`.
        public let sign: String
        /// Rupees with Indian grouping, e.g. `"1,24,560"`.
        public let rupees: String
        /// Two digits, e.g. `"00"`.
        public let paise: String
    }

    public enum SignStyle: Sendable {
        /// Only negatives get a sign.
        case automatic
        /// Credits as `+`, everything else plain. For money coming in.
        case plusIfPositive
    }

    public static func parts(paise: Int64, sign: SignStyle = .automatic) -> Parts {
        let magnitude = paise.magnitude
        let signText: String
        if paise < 0 {
            signText = "-"
        } else if paise > 0, sign == .plusIfPositive {
            signText = "+"
        } else {
            signText = ""
        }
        return Parts(
            sign: signText,
            rupees: groupIndian(magnitude / 100),
            paise: String(format: "%02d", Int(magnitude % 100))
        )
    }

    /// `"₹ 1,24,560.00"`, or `"+₹ 500.00"` with `.plusIfPositive`.
    public static func string(paise: Int64, sign: SignStyle = .automatic) -> String {
        let p = parts(paise: paise, sign: sign)
        return "\(p.sign)₹ \(p.rupees).\(p.paise)"
    }

    /// Short, for sentences: `"₹1,200"`, or `"₹99.50"` when there are paise.
    public static func short(paise: Int64) -> String {
        let p = parts(paise: paise)
        return "\(p.sign)₹\(p.rupees)" + (p.paise == "00" ? "" : ".\(p.paise)")
    }

    /// Words for VoiceOver, e.g. `"1,24,560 rupees and 50 paise"`.
    public static func spoken(paise: Int64) -> String {
        let p = parts(paise: paise)
        let rupees = "\(p.sign)\(p.rupees) rupees"
        return p.paise == "00" ? rupees : "\(rupees) and \(Int(p.paise)!) paise"
    }

    /// Largest amount `paise(from:)` accepts: ₹ 1,00,00,000 (one crore).
    public static let maxInputPaise: Int64 = 1_00_00_000_00

    /// Reads what someone typed into an amount field: `"250"`, `"1,250.5"`,
    /// `"₹ 99.99"`. Returns `nil` for anything that isn't a clear amount:
    /// letters, two dots, more than two decimal places, or over one crore.
    public static func paise(from input: String) -> Int64? {
        let cleaned = input.filter { !" ,₹".contains($0) }
        let pieces = cleaned.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...2).contains(pieces.count),
              pieces.allSatisfy({ $0.allSatisfy(\.isASCIIDigit) }),
              !(pieces[0].isEmpty && (pieces.count == 1 || pieces[1].isEmpty)),
              pieces[0].count <= 9
        else { return nil }

        let rupees = Int64(pieces[0]) ?? 0
        var fraction: Int64 = 0
        if pieces.count == 2 {
            guard pieces[1].count <= 2 else { return nil }
            fraction = Int64(pieces[1].padding(toLength: 2, withPad: "0", startingAt: 0)) ?? 0
        }
        let total = rupees * 100 + fraction
        return total <= maxInputPaise ? total : nil
    }

    /// Last three digits, then groups of two: 12345678 → "1,23,45,678".
    /// Done by hand so it never depends on the device's locale.
    static func groupIndian(_ value: UInt64) -> String {
        let digits = String(value)
        guard digits.count > 3 else { return digits }
        var head = String(digits.dropLast(3))
        let tail = String(digits.suffix(3))
        var groups: [String] = []
        while head.count > 2 {
            groups.insert(String(head.suffix(2)), at: 0)
            head = String(head.dropLast(2))
        }
        groups.insert(head, at: 0)
        return (groups + [tail]).joined(separator: ",")
    }
}

private extension Character {
    var isASCIIDigit: Bool { ("0"..."9").contains(self) }
}
