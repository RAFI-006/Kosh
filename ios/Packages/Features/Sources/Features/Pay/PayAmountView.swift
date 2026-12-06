import SwiftUI
import Domain
import DesignSystem

struct PayAmountView: View {
    @Environment(\.koshScreen) private var screen
    @AppStorage(KoshSettingsKey.hideBalances) private var hideBalances = false
    @Bindable var viewModel: PayViewModel
    @FocusState private var amountFocused: Bool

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
        .onAppear { amountFocused = true }
    }

    private var amountField: some View {
        VStack(spacing: KoshSpacing.xs) {
            HStack(alignment: .firstTextBaseline, spacing: KoshSpacing.xxs) {
                Text("₹")
                    .font(.system(size: screen.font(28), weight: .semibold))
                    .foregroundStyle(KoshColor.textSecondary)
                TextField("0", text: $viewModel.amountText)
                    .font(.system(size: screen.font(48), weight: .bold).monospacedDigit())
                    .foregroundStyle(KoshColor.textPrimary)
                    .keyboardType(.decimalPad)
                    .focused($amountFocused)
                    .fixedSize()
                    .accessibilityLabel("Amount in rupees")
                    .accessibilityIdentifier("amountField")
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .onTapGesture { amountFocused = true }

            amountMessage
                .font(KoshFont.subhead(screen))
                .multilineTextAlignment(.center)
        }
    }

    @ViewBuilder
    private var amountMessage: some View {
        if let error = viewModel.amountError {
            Label(error, systemImage: "exclamationmark.circle")
                .foregroundStyle(KoshColor.error)
        } else if let account = viewModel.fromAccount {
            Text(hideBalances ? "Balance hidden" : "Available \(KoshMoney.string(paise: account.balance.paise))")
                .foregroundStyle(KoshColor.textSecondary)
        }
    }

    @ViewBuilder
    private var fromAccount: some View {
        if viewModel.accounts.isEmpty {
            InfoBanner(.warning, message: "We couldn't load your accounts. Go back and try again.")
        } else {
            HStack {
                Text("From")
                    .font(KoshFont.subhead(screen))
                    .foregroundStyle(KoshColor.textSecondary)
                Spacer()
                Picker("From account", selection: $viewModel.fromAccountID) {
                    ForEach(viewModel.accounts) { account in
                        Text("\(account.name) •••• \(account.lastFour)").tag(Optional(account.id))
                    }
                }
                .pickerStyle(.menu)
                .tint(KoshColor.primary)
            }
            .koshCard(padding: KoshSpacing.m)
        }
    }

    private var noteField: some View {
        VStack(alignment: .trailing, spacing: KoshSpacing.xxs) {
            TextField("Add a note (optional)", text: $viewModel.note)
                .font(KoshFont.body(screen))
                .submitLabel(.done)
                .koshCard(padding: KoshSpacing.m)
            Text("\(viewModel.note.count)/\(PayViewModel.noteLimit)")
                .font(KoshFont.caption(screen))
                .foregroundStyle(KoshColor.textSecondary)
                .accessibilityLabel("\(viewModel.note.count) of \(PayViewModel.noteLimit) characters")
        }
    }
}

/// Avatar, name and handle of whoever is being paid.
struct PayeeHeader: View {
    @Environment(\.koshScreen) private var screen
    let person: Person

    var body: some View {
        VStack(spacing: KoshSpacing.xs) {
            InitialsAvatar(name: person.name, size: screen.square(64))
            Text(person.name)
                .font(KoshFont.headline(screen))
                .foregroundStyle(KoshColor.textPrimary)
            Text("@\(person.handle)")
                .font(KoshFont.subhead(screen))
                .foregroundStyle(KoshColor.textSecondary)
        }
        .accessibilityElement(children: .combine)
    }
}
