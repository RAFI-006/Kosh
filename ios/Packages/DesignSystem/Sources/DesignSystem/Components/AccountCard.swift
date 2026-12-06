import SwiftUI

/// A secondary account: white card with type, masked number and balance.
public struct AccountCard: View {
    @Environment(\.koshScreen) private var screen

    private let accountName: String
    private let lastFour: String
    private let balancePaise: Int64
    private let isHidden: Bool

    public init(accountName: String, lastFour: String, balancePaise: Int64, isHidden: Bool) {
        self.accountName = accountName
        self.lastFour = lastFour
        self.balancePaise = balancePaise
        self.isHidden = isHidden
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: screen.h(KoshSpacing.s)) {
            Text(accountName)
                .font(KoshFont.headline(screen))
                .foregroundStyle(KoshColor.textPrimary)
                // Same height as BalanceCard's title row, which holds a 44 pt button.
                .frame(minHeight: KoshSpacing.minTapTarget, alignment: .leading)

            Text("Available balance")
                .font(KoshFont.subhead(screen))
                .foregroundStyle(KoshColor.textSecondary)

            AmountText(paise: balancePaise, size: screen.font(34), weight: .bold, isHidden: isHidden)
                .foregroundStyle(KoshColor.textPrimary)

            Text("•••• \(lastFour)")
                .font(KoshFont.subhead(screen).monospacedDigit())
                .foregroundStyle(KoshColor.textSecondary)
                .accessibilityLabel("Account ending \(lastFour.map(String.init).joined(separator: " "))")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .koshCard(padding: screen.w(KoshSpacing.l))
    }
}

#Preview {
    AccountCard(accountName: "Current", lastFour: "7390", balancePaise: 4_200_000, isHidden: false)
        .padding()
        .background(KoshColor.background)
}
