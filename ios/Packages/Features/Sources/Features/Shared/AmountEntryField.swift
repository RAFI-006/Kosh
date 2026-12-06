import SwiftUI
import DesignSystem

/// Big centred "₹ 0" input with the number keypad, plus one line under it
/// for a hint or an error. Used by Pay and Request.
struct AmountEntryField: View {
    @Environment(\.koshScreen) private var screen
    @Binding var text: String
    /// Shown in red when set; otherwise `hint` is shown in grey.
    let error: String?
    let hint: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: KoshSpacing.xs) {
            HStack(alignment: .firstTextBaseline, spacing: KoshSpacing.xxs) {
                Text("₹")
                    .font(.system(size: screen.font(28), weight: .semibold))
                    .foregroundStyle(KoshColor.textSecondary)
                TextField("0", text: $text)
                    .font(.system(size: screen.font(48), weight: .bold).monospacedDigit())
                    .foregroundStyle(KoshColor.textPrimary)
                    .keyboardType(.decimalPad)
                    .focused($focused)
                    .fixedSize()
                    .accessibilityLabel("Amount in rupees")
                    .accessibilityIdentifier("amountField")
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .onTapGesture { focused = true }

            Group {
                if let error {
                    Label(error, systemImage: "exclamationmark.circle")
                        .foregroundStyle(KoshColor.error)
                } else if let hint {
                    Text(hint).foregroundStyle(KoshColor.textSecondary)
                }
            }
            .font(KoshFont.subhead(screen))
            .multilineTextAlignment(.center)
        }
        .onAppear { focused = true }
    }
}

/// Plain-language problems with a typed amount, shared by Pay and Request.
enum AmountRules {
    /// `nil` when nothing is typed or the amount is fine.
    static func error(for text: String, maxPaise: Int64? = nil) -> String? {
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        guard let paise = KoshMoney.paise(from: text) else { return "Enter an amount like 250 or 250.50." }
        guard paise > 0 else { return "Enter an amount more than ₹ 0." }
        if let maxPaise, paise > maxPaise { return "Not enough balance in this account." }
        return nil
    }
}

/// Note input with a live character count.
struct NoteField: View {
    @Environment(\.koshScreen) private var screen
    @Binding var text: String
    let limit: Int
    var placeholder = "Add a note (optional)"

    var body: some View {
        VStack(alignment: .trailing, spacing: KoshSpacing.xxs) {
            TextField(placeholder, text: $text)
                .font(KoshFont.body(screen))
                .submitLabel(.done)
                .koshCard(padding: KoshSpacing.m)
            Text("\(text.count)/\(limit)")
                .font(KoshFont.caption(screen))
                .foregroundStyle(KoshColor.textSecondary)
                .accessibilityLabel("\(text.count) of \(limit) characters")
        }
    }
}
