import SwiftUI
import Domain
import DesignSystem

/// To, from, amount, fee and total, then Face ID. Every payment passes
/// through here (docs/DESIGN.md §8, "Always confirm money").
struct PayReviewView: View {
    @Environment(\.koshScreen) private var screen
    let viewModel: PayViewModel

    var body: some View {
        ScrollView {
            VStack(spacing: screen.h(KoshSpacing.l)) {
                if let draft = viewModel.draft {
                    PayeeHeader(person: draft.payee)
                    AmountText(paise: draft.amount.paise, size: screen.font(40), weight: .bold)
                        .foregroundStyle(KoshColor.textPrimary)
                    details(draft)
                }
                if let message = viewModel.sendError {
                    InfoBanner(.error, message: message)
                }
            }
            .koshContentColumn()
            .padding(.vertical, screen.h(KoshSpacing.l))
        }
        .background(KoshColor.background)
        .safeAreaInset(edge: .bottom) { actions }
        .navigationTitle("Review")
        .navigationBarTitleDisplayMode(.inline)
        // No going back mid-send (this also turns off the back swipe).
        .navigationBarBackButtonHidden(viewModel.sendState != .idle)
    }

    private func details(_ draft: TransferDraft) -> some View {
        VStack(spacing: 0) {
            DetailRow("To", text: draft.payee.name)
            DetailRow("Account", text: draft.payee.detail)
            Divider().overlay(KoshColor.divider)
            if let account = viewModel.fromAccount {
                DetailRow("From", text: "\(account.name) •••• \(account.lastFour)")
                Divider().overlay(KoshColor.divider)
            }
            DetailRow("Amount") { AmountText(paise: draft.amount.paise, size: screen.font(15), weight: .medium) }
            Divider().overlay(KoshColor.divider)
            DetailRow("Fee") { AmountText(paise: 0, size: screen.font(15), weight: .medium) }
            Divider().overlay(KoshColor.divider)
            DetailRow("Total") { AmountText(paise: draft.amount.paise, size: screen.font(17), weight: .bold) }
            if let note = draft.note {
                Divider().overlay(KoshColor.divider)
                DetailRow("Note", text: note)
            }
        }
        .koshCard(padding: KoshSpacing.m)
    }

    private var actions: some View {
        VStack(spacing: KoshSpacing.s) {
            PrimaryButton(
                viewModel.sendError == nil ? "Confirm with Face ID" : "Try again",
                systemImage: "faceid",
                isLoading: viewModel.sendState != .idle
            ) {
                Task { await viewModel.confirmAndSend() }
            }
            Label("Secured by Face ID", systemImage: "lock.fill")
                .font(KoshFont.caption(screen))
                .foregroundStyle(KoshColor.textSecondary)
            SecondaryButton("Cancel") { viewModel.reset() }
                .disabled(viewModel.sendState != .idle)
        }
        .koshContentColumn()
        .padding(.vertical, KoshSpacing.s)
        .background(KoshColor.background)
    }
}
