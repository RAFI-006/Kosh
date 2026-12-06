import SwiftUI

/// One line of history: avatar, name, detail line, amount on the right.
/// Money in is green with a `+`; money out stays dark (docs/DESIGN.md §2).
public struct TransactionRow: View {
    @Environment(\.koshScreen) private var screen

    private let title: String
    private let subtitle: String
    private let amountPaise: Int64
    private let isHidden: Bool

    /// - Parameter amountPaise: Positive for money in, negative for money out.
    public init(title: String, subtitle: String, amountPaise: Int64, isHidden: Bool = false) {
        self.title = title
        self.subtitle = subtitle
        self.amountPaise = amountPaise
        self.isHidden = isHidden
    }

    public var body: some View {
        HStack(spacing: screen.w(KoshSpacing.s)) {
            InitialsAvatar(name: title, size: screen.square(44))

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(KoshFont.body(screen).weight(.medium))
                    .foregroundStyle(KoshColor.textPrimary)
                    .lineLimit(1)
                Text(subtitle)
                    .font(KoshFont.subhead(screen))
                    .foregroundStyle(KoshColor.textSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: KoshSpacing.xs)

            AmountText(paise: amountPaise, size: screen.font(17), sign: .plusIfPositive, isHidden: isHidden)
                .foregroundStyle(amountPaise > 0 ? KoshColor.success : KoshColor.moneyOut)
        }
        .padding(.vertical, screen.h(KoshSpacing.xs))
        .frame(minHeight: KoshSpacing.minTapTarget)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        let amount = isHidden ? "amount hidden" : KoshMoney.spoken(paise: abs(amountPaise))
        let verb = amountPaise > 0 ? "Received \(amount) from" : "Sent \(amount) to"
        return "\(verb) \(title). \(subtitle)"
    }
}

#Preview {
    VStack {
        TransactionRow(title: "Amit Shah", subtitle: "Dinner · 2:15 PM", amountPaise: -50_000)
        TransactionRow(title: "Priya Nair", subtitle: "Concert tickets · 11:02 AM", amountPaise: 120_000)
    }
    .padding()
}
