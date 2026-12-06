import SwiftUI
import Domain
import DesignSystem

/// Small round label: Pending (amber), Paid (green), Declined (grey).
struct RequestStatusChip: View {
    @Environment(\.koshScreen) private var screen
    let status: PaymentRequest.Status

    var body: some View {
        Text(title)
            .font(KoshFont.caption(screen).weight(.semibold))
            .foregroundStyle(foreground)
            .padding(.horizontal, KoshSpacing.xs)
            .padding(.vertical, KoshSpacing.xxs)
            .background(background, in: Capsule())
    }

    private var title: String {
        switch status {
        case .pending: "Pending"
        case .paid: "Paid"
        case .declined: "Declined"
        }
    }

    private var foreground: Color {
        switch status {
        case .pending: KoshColor.onWarningContainer
        case .paid: KoshColor.onSuccessContainer
        case .declined: KoshColor.textSecondary
        }
    }

    private var background: Color {
        switch status {
        case .pending: KoshColor.warningContainer
        case .paid: KoshColor.successContainer
        case .declined: KoshColor.divider
        }
    }
}

extension PaymentRequest {
    /// "Movie tickets", or a plain description when there's no note.
    var summary: String {
        if let note, !note.isEmpty { return note }
        return direction == .incoming ? "Asked you to pay" : "You asked"
    }
}
