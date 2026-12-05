/// An amount in Indian rupees, stored as whole paise so arithmetic is exact.
///
/// `12_550` means ₹125.50. Formatting for display belongs in the UI layer.
public struct Money: Hashable, Sendable, Comparable {
    public let paise: Int64

    public init(paise: Int64) {
        self.paise = paise
    }

    public static let zero = Money(paise: 0)

    public static func + (lhs: Money, rhs: Money) -> Money {
        Money(paise: lhs.paise + rhs.paise)
    }

    public static func - (lhs: Money, rhs: Money) -> Money {
        Money(paise: lhs.paise - rhs.paise)
    }

    public static func < (lhs: Money, rhs: Money) -> Bool {
        lhs.paise < rhs.paise
    }
}
