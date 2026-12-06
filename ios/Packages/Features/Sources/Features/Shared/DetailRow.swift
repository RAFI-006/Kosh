import SwiftUI
import DesignSystem

/// "Label ........ value" line for review and receipt cards.
struct DetailRow<Value: View>: View {
    @Environment(\.koshScreen) private var screen
    private let label: String
    private let value: Value

    init(_ label: String, @ViewBuilder value: () -> Value) {
        self.label = label
        self.value = value()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: KoshSpacing.m) {
            Text(label)
                .font(KoshFont.subhead(screen))
                .foregroundStyle(KoshColor.textSecondary)
            Spacer(minLength: 0)
            value
                .font(KoshFont.subhead(screen).weight(.medium))
                .foregroundStyle(KoshColor.textPrimary)
                .multilineTextAlignment(.trailing)
        }
        .padding(.vertical, KoshSpacing.xs)
        .accessibilityElement(children: .combine)
    }
}

extension DetailRow where Value == Text {
    init(_ label: String, text: String) {
        self.init(label) { Text(text) }
    }
}
