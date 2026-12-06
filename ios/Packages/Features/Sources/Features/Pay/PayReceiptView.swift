import SwiftUI
import Domain
import DesignSystem

/// Shown once the money has gone: what was sent, to whom, and the reference.
struct PayReceiptView: View {
    @Environment(\.koshScreen) private var screen
    let transaction: Domain.Transaction
    let fromAccount: Account?
    let onDone: () -> Void
    @State private var appeared = false

    var body: some View {
        VStack(spacing: screen.h(KoshSpacing.l)) {
            Spacer()

            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: screen.square(72)))
                .foregroundStyle(KoshColor.success)
                .symbolEffect(.bounce, value: appeared)
                .accessibilityHidden(true)

            VStack(spacing: KoshSpacing.xs) {
                Text("Money sent")
                    .font(KoshFont.title(screen))
                    .foregroundStyle(KoshColor.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                AmountText(paise: transaction.amount.paise, size: screen.font(34), weight: .bold)
                    .foregroundStyle(KoshColor.textPrimary)
                Text("to \(transaction.counterparty.name)")
                    .font(KoshFont.body(screen))
                    .foregroundStyle(KoshColor.textSecondary)
            }

            VStack(spacing: 0) {
                DetailRow("Reference") {
                    Text(transaction.reference).monospaced().textSelection(.enabled)
                }
                if let fromAccount {
                    Divider().overlay(KoshColor.divider)
                    DetailRow("From", text: "\(fromAccount.name) •••• \(fromAccount.lastFour)")
                }
                Divider().overlay(KoshColor.divider)
                DetailRow("Date", text: transaction.date.formatted(date: .abbreviated, time: .shortened))
                if let note = transaction.note {
                    Divider().overlay(KoshColor.divider)
                    DetailRow("Note", text: note)
                }
            }
            .koshCard(padding: KoshSpacing.m)

            Spacer()

            PrimaryButton("Done", action: onDone)
        }
        .koshContentColumn()
        .padding(.vertical, screen.h(KoshSpacing.m))
        .background(KoshColor.background)
        .sensoryFeedback(.success, trigger: appeared)
        .onAppear { appeared = true }
    }
}
