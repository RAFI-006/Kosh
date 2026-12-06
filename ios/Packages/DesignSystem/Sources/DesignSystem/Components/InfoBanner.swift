import SwiftUI

/// A rounded notice in a light tint of its meaning colour, with an icon
/// and an optional action such as "Try again".
public struct InfoBanner: View {
    public enum Kind: Sendable {
        case info, success, warning, error

        var tint: Color {
            switch self {
            case .info: KoshColor.primary
            case .success: KoshColor.success
            case .warning: KoshColor.warning
            case .error: KoshColor.error
            }
        }

        var background: Color {
            switch self {
            case .info: KoshColor.primaryContainer
            case .success: KoshColor.successContainer
            case .warning: KoshColor.warningContainer
            case .error: KoshColor.errorContainer
            }
        }

        var foreground: Color {
            switch self {
            case .info: KoshColor.onPrimaryContainer
            case .success: KoshColor.onSuccessContainer
            case .warning: KoshColor.onWarningContainer
            case .error: KoshColor.onErrorContainer
            }
        }

        var systemImage: String {
            switch self {
            case .info: "info.circle"
            case .success: "checkmark.circle"
            case .warning: "exclamationmark.triangle"
            case .error: "exclamationmark.octagon"
            }
        }
    }

    @Environment(\.koshScreen) private var screen

    private let kind: Kind
    private let message: String
    private let actionTitle: String?
    private let action: (() -> Void)?

    public init(_ kind: Kind, message: String, actionTitle: String? = nil, action: (() -> Void)? = nil) {
        self.kind = kind
        self.message = message
        self.actionTitle = actionTitle
        self.action = action
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: KoshSpacing.s) {
            Image(systemName: kind.systemImage)
                .foregroundStyle(kind.tint)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: KoshSpacing.xs) {
                Text(message)
                    .font(KoshFont.subhead(screen))
                    .foregroundStyle(kind.foreground)
                    .fixedSize(horizontal: false, vertical: true)
                if let actionTitle, let action {
                    Button(actionTitle, action: action)
                        .font(KoshFont.subhead(screen).weight(.semibold))
                        .foregroundStyle(kind.tint)
                        .frame(minHeight: KoshSpacing.minTapTarget)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(KoshSpacing.m)
        .background(kind.background, in: RoundedRectangle(cornerRadius: KoshSpacing.buttonRadius, style: .continuous))
    }
}

#Preview {
    VStack {
        InfoBanner(.error, message: "We couldn't load your accounts. Check your connection.", actionTitle: "Try again") {}
        InfoBanner(.warning, message: "New payee: lower limit for 24 hours.")
    }
    .padding()
}
