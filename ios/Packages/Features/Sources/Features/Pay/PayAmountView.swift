import SwiftUI
import Domain
import DesignSystem

struct PayAmountView: View {
    @Environment(\.koshScreen) private var screen
    @AppStorage(KoshSettingsKey.hideBalances) private var hideBalances = false
    @Bindable var viewModel: PayViewModel

    var body: some View {
        ScrollView {
            VStack(spacing: screen.h(KoshSpacing.l)) {
                if let payee = viewModel.payee {
                    PayeeHeader(person: payee)
                }
                amountField
                fromAccount
                noteField
            }
            .koshContentColumn()
            .padding(.vertical, screen.h(KoshSpacing.l))
        }
        .scrollDismissesKeyboard(.interactively)
        .background(KoshColor.background)
        .safeAreaInset(edge: .bottom) {
            PrimaryButton("Review payment") { viewModel.review() }
                .disabled(!viewModel.canReview)
                .koshContentColumn()
                .padding(.vertical, KoshSpacing.s)
                .background(KoshColor.background)
        }
        .navigationTitle("Amount")
        .navigationBarTitleDisplayMode(.inline)
        // Opened straight from a person's page, the find step may not have loaded yet.
        .task { if viewModel.accounts.isEmpty { await viewModel.load() } }
    }

    private var amountField: some View {
        AmountEntryField(
            text: $viewModel.amountText,
            error: viewModel.amountError,
            hint: viewModel.fromAccount.map { account in
                hideBalances ? "Balance hidden" : "Available \(KoshMoney.string(paise: account.balance.paise))"
            }
        )
    }

    @ViewBuilder
    private var fromAccount: some View {
        if viewModel.accounts.isEmpty {
            if viewModel.hasLoaded {
                InfoBanner(.warning, message: "We couldn't load your accounts. Go back and try again.")
            } else {
                ProgressView()
            }
        } else {
            accountPicker
        }
    }

    /// A menu with a one-line label, so "Savings •••• 4821" doesn't wrap.
    private var accountPicker: some View {
        HStack {
            Text("From")
                .font(KoshFont.subhead(screen))
                .foregroundStyle(KoshColor.textSecondary)
            Spacer()
            Menu {
                Picker("From account", selection: $viewModel.fromAccountID) {
                    ForEach(viewModel.accounts) { account in
                        Text("\(account.name) •••• \(account.lastFour)").tag(Optional(account.id))
                    }
                }
            } label: {
                HStack(spacing: KoshSpacing.xxs) {
                    if let account = viewModel.fromAccount {
                        Text("\(account.name) •••• \(account.lastFour)")
                            .lineLimit(1)
                    }
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.footnote)
                }
                .font(KoshFont.subhead(screen).weight(.medium))
                .foregroundStyle(KoshColor.primary)
                .frame(minHeight: KoshSpacing.minTapTarget)
            }
            .accessibilityLabel("From account")
            .accessibilityValue(viewModel.fromAccount.map { "\($0.name), ending \($0.lastFour)" } ?? "")
        }
        .koshCard(padding: KoshSpacing.m)
    }

    private var noteField: some View {
        NoteField(text: $viewModel.note, limit: PayViewModel.noteLimit)
    }
}

/// Avatar, name and bank account of whoever is being paid.
struct PayeeHeader: View {
    @Environment(\.koshScreen) private var screen
    let person: Person

    var body: some View {
        VStack(spacing: KoshSpacing.xs) {
            InitialsAvatar(name: person.name, size: screen.square(64))
            Text(person.name)
                .font(KoshFont.headline(screen))
                .foregroundStyle(KoshColor.textPrimary)
            Text(person.detail)
                .font(KoshFont.subhead(screen))
                .foregroundStyle(KoshColor.textSecondary)
        }
        .accessibilityElement(children: .combine)
    }
}
