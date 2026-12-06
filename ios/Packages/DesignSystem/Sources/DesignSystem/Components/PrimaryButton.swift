import SwiftUI

/// Full-width, 52 pt, brand gradient, white text. One per screen, for the main action.
/// Use `.disabled(_:)` to turn it off; it fades to show it.
public struct PrimaryButton: View {
    @Environment(\.isEnabled) private var isEnabled

    private let title: String
    private let systemImage: String?
    private let isLoading: Bool
    private let action: () -> Void

    /// - Parameter isLoading: Shows a spinner and ignores taps, e.g. while sending.
    public init(_ title: String, systemImage: String? = nil, isLoading: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.isLoading = isLoading
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            ZStack {
                if isLoading {
                    ProgressView().tint(KoshColor.onPrimary)
                } else {
                    HStack(spacing: KoshSpacing.xs) {
                        if let systemImage { Image(systemName: systemImage) }
                        Text(title)
                    }
                }
            }
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(KoshColor.onPrimary)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(
                KoshColor.brandGradient,
                in: RoundedRectangle(cornerRadius: KoshSpacing.buttonRadius, style: .continuous)
            )
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .allowsHitTesting(!isLoading)
        .accessibilityLabel(title)
        .accessibilityValue(isLoading ? "In progress" : "")
    }
}

#Preview {
    VStack {
        PrimaryButton("Confirm with Face ID", systemImage: "faceid") {}
        PrimaryButton("Sending", isLoading: true) {}
        PrimaryButton("Review payment") {}.disabled(true)
    }
    .padding()
}
