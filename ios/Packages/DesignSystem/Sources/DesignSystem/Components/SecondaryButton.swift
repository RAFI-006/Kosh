import SwiftUI

/// Full-width, white with a 1 pt divider border. For the other choice, such as Cancel.
public struct SecondaryButton: View {
    private let title: String
    private let action: () -> Void

    public init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(KoshColor.textPrimary)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(
                    KoshColor.card,
                    in: RoundedRectangle(cornerRadius: KoshSpacing.buttonRadius, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: KoshSpacing.buttonRadius, style: .continuous)
                        .strokeBorder(KoshColor.divider)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    SecondaryButton("Cancel") {}.padding()
}
