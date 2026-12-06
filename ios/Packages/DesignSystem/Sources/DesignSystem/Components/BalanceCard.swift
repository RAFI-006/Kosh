import SwiftUI

/// The main account card: brand gradient, white text, masked number,
/// balance and an eye toggle (docs/DESIGN.md §6).
public struct BalanceCard: View {
    @Environment(\.koshScreen) private var screen

    private let accountName: String
    private let lastFour: String
    private let balancePaise: Int64
    @Binding private var isHidden: Bool

    public init(accountName: String, lastFour: String, balancePaise: Int64, isHidden: Binding<Bool>) {
        self.accountName = accountName
        self.lastFour = lastFour
        self.balancePaise = balancePaise
        _isHidden = isHidden
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: screen.h(KoshSpacing.s)) {
            HStack {
                Text(accountName)
                    .font(KoshFont.headline(screen))
                Spacer()
                Button {
                    isHidden.toggle()
                } label: {
                    Image(systemName: isHidden ? "eye.slash" : "eye")
                        .frame(width: KoshSpacing.minTapTarget, height: KoshSpacing.minTapTarget)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(isHidden ? "Show balance" : "Hide balance")
            }

            Text("Available balance")
                .font(KoshFont.subhead(screen))
                .opacity(0.8)

            AmountText(paise: balancePaise, size: screen.font(34), weight: .bold, isHidden: isHidden)

            Text("•••• \(lastFour)")
                .font(KoshFont.subhead(screen).monospacedDigit())
                .opacity(0.8)
                .accessibilityLabel("Account ending \(lastFour.map(String.init).joined(separator: " "))")
        }
        .foregroundStyle(KoshColor.onPrimary)
        .padding(screen.w(KoshSpacing.l))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            KoshColor.brandGradient,
            in: RoundedRectangle(cornerRadius: KoshSpacing.cardRadius, style: .continuous)
        )
        .shadow(color: KoshColor.deepIndigo.opacity(0.25), radius: 12, y: 6)
    }
}

#Preview {
    @Previewable @State var hidden = false
    BalanceCard(accountName: "Savings", lastFour: "4821", balancePaise: 12_550_000, isHidden: $hidden)
        .padding()
}
