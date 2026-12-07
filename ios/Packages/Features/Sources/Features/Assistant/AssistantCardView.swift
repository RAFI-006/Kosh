import SwiftUI
import AI
import Domain
import DesignSystem

/// Draws one `AssistantCard` inside an answer. Every value here came from
/// a tool, never from the model's words.
struct AssistantCardView: View {
    let card: AssistantCard
    let viewModel: AssistantViewModel
    let onOpenScreen: @MainActor (AppScreen) -> Void

    var body: some View {
        switch card {
        case .transferDraft(let draft, let from):
            TransferDraftCard(draft: draft, from: from, viewModel: viewModel)
        case .requestDraft(let draft):
            RequestDraftCard(draft: draft, viewModel: viewModel)
        case .accounts(let accounts):
            AccountsListCard(accounts: accounts)
        case .transactions(let title, let transactions):
            TransactionsListCard(title: title, transactions: transactions)
        case .summary(let summary):
            SummaryCard(summary: summary)
        case .requests(let requests):
            RequestsListCard(requests: requests)
        case .openScreen(let screen):
            SecondaryButton("Open \(screen.title)") { onOpenScreen(screen) }
        case .payees(let payees):
            PayeesListCard(payees: payees, viewModel: viewModel)
        }
    }
}

/// A light inset panel, so cards inside the white AI card stand apart.
private struct CardPanel<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(KoshSpacing.s)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(KoshColor.background, in: RoundedRectangle(cornerRadius: KoshSpacing.buttonRadius, style: .continuous))
    }
}

private struct PanelTitle: View {
    @Environment(\.koshScreen) private var screen
    let text: String

    var body: some View {
        Text(text)
            .font(KoshFont.headline(screen))
            .foregroundStyle(KoshColor.textPrimary)
            .padding(.bottom, KoshSpacing.xs)
    }
}

// MARK: - Drafts

private struct TransferDraftCard: View {
    @Environment(\.koshScreen) private var screen
    let draft: TransferDraft
    let from: Account
    let viewModel: AssistantViewModel

    var body: some View {
        let state = viewModel.state(of: draft)
        VStack(alignment: .leading, spacing: KoshSpacing.s) {
            CardPanel {
                PanelTitle(text: "Payment to review")
                DetailRow("To", text: draft.payee.name)
                DetailRow("Account", text: draft.payee.detail)
                DetailRow("From", text: "\(from.name) •••• \(from.lastFour)")
                DetailRow("Amount") { AmountText(paise: draft.amount.paise, size: screen.font(17), weight: .bold) }
                if let note = draft.note {
                    DetailRow("Note", text: note)
                }
            }
            switch state {
            case .ready, .confirming, .sending, .failed:
                if case .failed(let message) = state {
                    InfoBanner(.error, message: message)
                }
                PrimaryButton(
                    isFailed(state) ? "Try again" : "Confirm with Face ID",
                    systemImage: "faceid",
                    isLoading: state == .confirming || state == .sending
                ) {
                    Task { await viewModel.confirm(draft) }
                }
                SecondaryButton("Cancel") { viewModel.cancel(draft) }
                    .disabled(state == .confirming || state == .sending)
            case .sent(let transaction):
                InfoBanner(.success, message: "Sent \(KoshMoney.string(paise: transaction.amount.paise)) to \(transaction.counterparty.name). Ref \(transaction.reference).")
            case .cancelled:
                Text("Cancelled. Nothing was sent.")
                    .font(KoshFont.subhead(screen))
                    .foregroundStyle(KoshColor.textSecondary)
            }
        }
    }

    private func isFailed(_ state: AssistantViewModel.TransferState) -> Bool {
        if case .failed = state { true } else { false }
    }
}

private struct RequestDraftCard: View {
    @Environment(\.koshScreen) private var screen
    let draft: RequestDraft
    let viewModel: AssistantViewModel

    var body: some View {
        let state = viewModel.state(of: draft)
        VStack(alignment: .leading, spacing: KoshSpacing.s) {
            CardPanel {
                PanelTitle(text: "Request to review")
                DetailRow("From", text: "\(draft.person.name) (\(draft.person.detail))")
                DetailRow("Amount") { AmountText(paise: draft.amount.paise, size: screen.font(17), weight: .bold) }
                if let note = draft.note {
                    DetailRow("Note", text: note)
                }
            }
            switch state {
            case .ready, .sending, .failed:
                if case .failed(let message) = state {
                    InfoBanner(.error, message: message)
                }
                PrimaryButton("Send request", isLoading: state == .sending) {
                    Task { await viewModel.send(draft) }
                }
                SecondaryButton("Cancel") { viewModel.cancel(draft) }
                    .disabled(state == .sending)
            case .sent(let request):
                InfoBanner(.success, message: "Request sent. We've asked \(request.counterparty.name) to pay you.")
            case .cancelled:
                Text("Cancelled. Nothing was sent.")
                    .font(KoshFont.subhead(screen))
                    .foregroundStyle(KoshColor.textSecondary)
            }
        }
    }
}

// MARK: - Read-only cards

private struct AccountsListCard: View {
    @Environment(\.koshScreen) private var screen
    @AppStorage(KoshSettingsKey.hideBalances) private var hideBalances = false
    let accounts: [Account]

    var body: some View {
        CardPanel {
            ForEach(accounts) { account in
                DetailRow("\(account.name) •••• \(account.lastFour)") {
                    AmountText(paise: account.balance.paise, size: screen.font(17), isHidden: hideBalances)
                }
            }
        }
    }
}

private struct TransactionsListCard: View {
    @AppStorage(KoshSettingsKey.hideBalances) private var hideBalances = false
    let title: String
    let transactions: [Domain.Transaction]

    var body: some View {
        CardPanel {
            PanelTitle(text: title)
            ForEach(transactions) { transaction in
                TransactionRow(
                    title: transaction.counterparty.name,
                    subtitle: "\(transaction.summary) · \(KoshDateText.dayAndTime(transaction.date, now: .now, calendar: .current))",
                    amountPaise: transaction.signedPaise,
                    isHidden: hideBalances
                )
            }
        }
    }
}

private struct SummaryCard: View {
    @Environment(\.koshScreen) private var screen
    let summary: SpendingSummary

    var body: some View {
        CardPanel {
            PanelTitle(text: "Summary, \(summary.periodTitle)")
            DetailRow("Sent") { AmountText(paise: summary.totalSent.paise, size: screen.font(15), weight: .medium) }
            DetailRow("Received") { AmountText(paise: summary.totalReceived.paise, size: screen.font(15), weight: .medium) }
            DetailRow("Payments", text: "\(summary.transactionCount)")
            ForEach(summary.byPerson.prefix(3)) { total in
                Divider().overlay(KoshColor.divider)
                HStack(spacing: KoshSpacing.s) {
                    InitialsAvatar(name: total.person.name, size: screen.square(32))
                    Text(total.person.name)
                        .font(KoshFont.subhead(screen))
                        .foregroundStyle(KoshColor.textPrimary)
                    Spacer(minLength: 0)
                    AmountText(paise: -total.sent.paise, size: screen.font(15))
                        .foregroundStyle(KoshColor.moneyOut)
                }
                .padding(.vertical, KoshSpacing.xxs)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// Your payees. Tapping one asks the assistant to pay them, which asks
/// how much: a payment still goes through a draft and Face ID.
private struct PayeesListCard: View {
    @Environment(\.koshScreen) private var screen
    let payees: [Person]
    let viewModel: AssistantViewModel

    var body: some View {
        CardPanel {
            PanelTitle(text: "Your payees")
            ForEach(payees) { person in
                Button {
                    Task { await viewModel.ask("Pay \(person.name)") }
                } label: {
                    HStack(spacing: KoshSpacing.s) {
                        InitialsAvatar(name: person.name, size: screen.square(40))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(person.name)
                                .font(KoshFont.body(screen).weight(.medium))
                                .foregroundStyle(KoshColor.textPrimary)
                            Text(person.detail)
                                .font(KoshFont.subhead(screen))
                                .foregroundStyle(KoshColor.textSecondary)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(KoshColor.textSecondary)
                    }
                    .padding(.vertical, KoshSpacing.xxs)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(person.name), \(person.detail)")
                .accessibilityHint("Pay \(person.firstName)")
                .accessibilityAddTraits(.isButton)
            }
        }
    }
}

private struct RequestsListCard: View {
    @Environment(\.koshScreen) private var screen
    let requests: [PaymentRequest]

    var body: some View {
        CardPanel {
            ForEach(requests) { request in
                HStack(spacing: KoshSpacing.s) {
                    InitialsAvatar(name: request.counterparty.name, size: screen.square(32))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(request.counterparty.name)
                            .font(KoshFont.subhead(screen).weight(.medium))
                            .foregroundStyle(KoshColor.textPrimary)
                        if let note = request.note {
                            Text(note)
                                .font(KoshFont.caption(screen))
                                .foregroundStyle(KoshColor.textSecondary)
                        }
                    }
                    Spacer(minLength: 0)
                    AmountText(paise: request.amount.paise, size: screen.font(15))
                        .foregroundStyle(KoshColor.textPrimary)
                }
                .padding(.vertical, KoshSpacing.xxs)
                .accessibilityElement(children: .combine)
            }
        }
    }
}
