import SwiftUI
import Domain
import DesignSystem

/// Which request sheet or dialog is open on a screen.
struct RequestActionState {
    /// Paying this incoming request (review + Face ID sheet).
    var paying: PaymentRequest?
    /// Asking before declining this one.
    var declining: PaymentRequest?
    /// The "Request money" sheet is open.
    var isAsking = false
}

extension View {
    /// The pay sheet, decline confirmation and request sheet, shared by
    /// Requests and a person's page.
    ///
    /// - Parameters:
    ///   - askPerson: Who the new request goes to; `nil` lets the user pick.
    ///   - onDecline: Declines the request (the screen's view model owns errors).
    ///   - onChange: Called after any sheet closes, so the screen reloads.
    func requestActions(
        _ state: Binding<RequestActionState>,
        askPerson: Person?,
        services: RequestServices,
        onDecline: @escaping (PaymentRequest) async -> Void,
        onChange: @escaping () async -> Void
    ) -> some View {
        self
            .sheet(item: state.paying, onDismiss: { Task { await onChange() } }) { request in
                PayRequestSheet(request: request, services: services)
            }
            .sheet(isPresented: state.isAsking, onDismiss: { Task { await onChange() } }) {
                RequestMoneySheet(person: askPerson, services: services)
            }
            .confirmationDialog(
                "Decline this request?",
                isPresented: Binding(
                    get: { state.wrappedValue.declining != nil },
                    set: { if !$0 { state.wrappedValue.declining = nil } }
                ),
                titleVisibility: .visible,
                presenting: state.wrappedValue.declining
            ) { request in
                Button("Decline \(KoshMoney.string(paise: request.amount.paise))", role: .destructive) {
                    Task { await onDecline(request) }
                }
                Button("Keep it", role: .cancel) {}
            } message: { request in
                Text("\(request.counterparty.name) will see that you said no. No money moves.")
            }
    }
}

/// Pay and Decline buttons for a pending incoming request.
struct RequestResponseButtons: View {
    @Environment(\.koshScreen) private var screen
    let request: PaymentRequest
    let onPay: () -> Void
    let onDecline: () -> Void

    var body: some View {
        HStack(spacing: KoshSpacing.xs) {
            Button("Decline", action: onDecline)
                .buttonStyle(.bordered)
                .tint(KoshColor.textSecondary)
                .accessibilityLabel("Decline request from \(request.counterparty.name)")
            Button("Pay", action: onPay)
                .buttonStyle(.borderedProminent)
                .tint(KoshColor.primary)
                .accessibilityLabel("Pay \(request.counterparty.name)")
        }
        .font(KoshFont.subhead(screen).weight(.semibold))
        .controlSize(.regular)
    }
}
