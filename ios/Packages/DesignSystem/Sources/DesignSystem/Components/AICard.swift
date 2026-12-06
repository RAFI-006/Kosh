import SwiftUI

/// What the assistant says: a white card with a violet sparkle and a
/// footer saying where it was made, e.g. "Generated on device · Private"
/// (docs/DESIGN.md §6). Put the answer's text and cards inside.
public struct AICard<Content: View>: View {
    @Environment(\.koshScreen) private var screen

    private let label: String
    private let content: Content

    public init(label: String = "Generated on device · Private", @ViewBuilder content: () -> Content) {
        self.label = label
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: KoshSpacing.s) {
            content
            HStack(spacing: KoshSpacing.xxs) {
                Image(systemName: "sparkles")
                    .foregroundStyle(KoshColor.aiAccent)
                    .accessibilityHidden(true)
                Text(label)
                    .foregroundStyle(KoshColor.textSecondary)
            }
            .font(KoshFont.caption(screen))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .koshCard(padding: KoshSpacing.m)
        .overlay(
            RoundedRectangle(cornerRadius: KoshSpacing.cardRadius, style: .continuous)
                .strokeBorder(KoshColor.aiAccent.opacity(0.18))
        )
    }
}

#Preview {
    AICard {
        Text("You paid Priya ₹800 this month, once.")
    }
    .padding()
    .background(KoshColor.background)
}
