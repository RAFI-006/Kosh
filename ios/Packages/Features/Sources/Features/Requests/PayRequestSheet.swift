import SwiftUI
import Observation
import Domain
import DesignSystem

/// Review → Face ID → paid, for a request someone sent you.
@MainActor
@Observable
final class PayRequestViewModel {
    enum State: Equatable { case idle, confirming, sending }

    let request: PaymentRequest
    /// The backend pays requests from your first account; shown so you know.
    private(set) var fromAccount: Account?
    private(set) var state: State = .idle
    private(set) var errorMessage: String?
    private(set) var paid: Domain.Transaction?

    private let services: RequestServices

    init(request: PaymentRequest, services: RequestServices) {
        self.request = request
        self.services = services
    }

    func load() async {
        fromAccount = try? await services.getAccounts.execute().first
    }

    func confirmAndPay() async {
        guard state == .idle, paid == nil else { return }
        errorMessage = nil

        state = .confirming
        let reason = "Pay \(KoshMoney.string(paise: request.amount.paise)) to \(request.counterparty.name)"
        switch await services.authenticator.authenticate(reason: reason) {
        case .approved: break
        case .cancelled:
            state = .idle
            return
        case .failed(let message):
            errorMessage = message
            state = .idle
            return
        }

        state = .sending
        do {
            paid = try await services.payRequest.execute(request)
        } catch TransferError.insufficientFunds {
            errorMessage = "Not enough balance in this account. Nothing was deducted."
        } catch TransferError.rejected(let message) {
            errorMessage = "\(message) Nothing was deducted."
        } catch {
            // Safe to retry: a request can only be paid once.
            errorMessage = "We couldn't confirm the payment. Check your connection and try again. A request is only ever paid once."
        }
        state = .idle
    }
}

struct PayRequestSheet: View {
    @Environment(\.koshScreen) private var screen
    @Environment(\.dismiss) private var dismiss
    @State private var viewModel: PayRequestViewModel

    init(request: PaymentRequest, services: RequestServices) {
        _viewModel = State(initialValue: PayRequestViewModel(request: request, services: services))
    }

    var body: some View {
        NavigationStack {
            Group {
                if let paid = viewModel.paid {
                    RequestDoneView(
                        title: "Paid",
                        paise: paid.amount.paise,
                        detail: "to \(paid.counterparty.name) · \(paid.reference)"
                    ) { dismiss() }
                } else {
                    review
                }
            }
            .background(KoshColor.background)
            .navigationTitle(viewModel.paid == nil ? "Pay request" : "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if viewModel.paid == nil {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                            .disabled(viewModel.state != .idle)
                    }
                }
            }
        }
        .interactiveDismissDisabled(viewModel.state != .idle)
        .task { await viewModel.load() }
    }

    private var review: some View {
        let request = viewModel.request
        return ScrollView {
            VStack(spacing: screen.h(KoshSpacing.l)) {
                PayeeHeader(person: request.counterparty)
                AmountText(paise: request.amount.paise, size: screen.font(40), weight: .bold)
                    .foregroundStyle(KoshColor.textPrimary)

                VStack(spacing: 0) {
                    DetailRow("To", text: "\(request.counterparty.name) (@\(request.counterparty.handle))")
                    if let account = viewModel.fromAccount {
                        Divider().overlay(KoshColor.divider)
                        DetailRow("From", text: "\(account.name) •••• \(account.lastFour)")
                    }
                    if let note = request.note {
                        Divider().overlay(KoshColor.divider)
                        DetailRow("For", text: note)
                    }
                    Divider().overlay(KoshColor.divider)
                    DetailRow("Fee") { AmountText(paise: 0, size: screen.font(15), weight: .medium) }
                    Divider().overlay(KoshColor.divider)
                    DetailRow("Total") { AmountText(paise: request.amount.paise, size: screen.font(17), weight: .bold) }
                }
                .koshCard(padding: KoshSpacing.m)

                if let message = viewModel.errorMessage {
                    InfoBanner(.error, message: message)
                }
            }
            .koshContentColumn()
            .padding(.vertical, screen.h(KoshSpacing.l))
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: KoshSpacing.s) {
                PrimaryButton(
                    viewModel.errorMessage == nil ? "Confirm with Face ID" : "Try again",
                    systemImage: "faceid",
                    isLoading: viewModel.state != .idle
                ) {
                    Task { await viewModel.confirmAndPay() }
                }
                Label("Secured by Face ID", systemImage: "lock.fill")
                    .font(KoshFont.caption(screen))
                    .foregroundStyle(KoshColor.textSecondary)
            }
            .koshContentColumn()
            .padding(.vertical, KoshSpacing.s)
            .background(KoshColor.background)
        }
    }
}

/// Green tick, a title, the amount and a line of detail, then Done.
struct RequestDoneView: View {
    @Environment(\.koshScreen) private var screen
    let title: String
    let paise: Int64
    let detail: String
    let onDone: () -> Void
    @State private var appeared = false

    var body: some View {
        VStack(spacing: screen.h(KoshSpacing.m)) {
            Spacer()
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: screen.square(64)))
                .foregroundStyle(KoshColor.success)
                .symbolEffect(.bounce, value: appeared)
                .accessibilityHidden(true)
            Text(title)
                .font(KoshFont.title(screen))
                .foregroundStyle(KoshColor.textPrimary)
                .accessibilityAddTraits(.isHeader)
            AmountText(paise: paise, size: screen.font(34), weight: .bold)
                .foregroundStyle(KoshColor.textPrimary)
            Text(detail)
                .font(KoshFont.subhead(screen))
                .foregroundStyle(KoshColor.textSecondary)
                .multilineTextAlignment(.center)
            Spacer()
            PrimaryButton("Done", action: onDone)
        }
        .koshContentColumn()
        .padding(.vertical, screen.h(KoshSpacing.m))
        .sensoryFeedback(.success, trigger: appeared)
        .onAppear { appeared = true }
    }
}
