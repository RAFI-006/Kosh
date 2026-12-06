import SwiftUI

/// A rupee amount with the ₹ and paise drawn smaller than the rupees,
/// per docs/DESIGN.md §3: `₹ 1,24,560.00`.
///
/// VoiceOver reads it in words. When `isHidden` is on, digits are replaced
/// with dots and VoiceOver says "Hidden".
public struct AmountText: View {
    private let paise: Int64
    private let size: CGFloat
    private let weight: Font.Weight
    private let sign: KoshMoney.SignStyle
    private let isHidden: Bool

    /// - Parameters:
    ///   - paise: Signed amount in paise; negatives show a `-`.
    ///   - size: Point size of the rupees. ₹ and paise use 60% of it.
    public init(
        paise: Int64,
        size: CGFloat,
        weight: Font.Weight = .semibold,
        sign: KoshMoney.SignStyle = .automatic,
        isHidden: Bool = false
    ) {
        self.paise = paise
        self.size = size
        self.weight = weight
        self.sign = sign
        self.isHidden = isHidden
    }

    public var body: some View {
        let small = Font.system(size: (size * 0.6).rounded(), weight: weight)
        let large = Font.system(size: size, weight: weight)
        let parts = KoshMoney.parts(paise: paise, sign: sign)

        Group {
            if isHidden {
                Text("\(Text("₹ ").font(small))\(Text("••••••").font(large))")
            } else {
                Text("\(Text("\(parts.sign)₹ ").font(small))\(Text(parts.rupees).font(large))\(Text(".\(parts.paise)").font(small))")
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isHidden ? "Hidden" : KoshMoney.spoken(paise: paise))
    }
}

#Preview {
    VStack(alignment: .leading, spacing: 12) {
        AmountText(paise: 12_456_000, size: 34, weight: .bold)
        AmountText(paise: 50_050, size: 17, sign: .plusIfPositive)
        AmountText(paise: -35_000, size: 17)
        AmountText(paise: 12_456_000, size: 34, weight: .bold, isHidden: true)
    }
    .padding()
}
