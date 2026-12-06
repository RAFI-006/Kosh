import SwiftUI
import Domain
import DesignSystem

/// Where Home can send you. The app's `Router` decides how to get there,
/// so Features never imports the app target.
public enum HomeRoute: Hashable, Sendable {
    case transactions
    case person(Person)
    case pay
    case request
    case scanQR
    case assistant
}

public struct HomeView: View {
    @Environment(\.koshScreen) private var screen
    @AppStorage(KoshSettingsKey.hideBalances) private var hideBalances = false
    /// `@State` keeps one view model for the life of the screen, even when
    /// the parent rebuilds `HomeView` (like a `State` object in Flutter).
    @State private var viewModel: HomeViewModel
    private let firstName: String?
    private let onNavigate: @MainActor (HomeRoute) -> Void

    /// - Parameter firstName: Added to the greeting: "Good evening, Rafi".
    public init(
        getAccounts: GetAccountsUseCase,
        getTransactions: GetTransactionsUseCase,
        firstName: String? = nil,
        onNavigate: @escaping @MainActor (HomeRoute) -> Void
    ) {
        _viewModel = State(initialValue: HomeViewModel(getAccounts: getAccounts, getTransactions: getTransactions))
        self.firstName = firstName
        self.onNavigate = onNavigate
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: screen.h(KoshSpacing.l)) {
                if let message = viewModel.errorMessage {
                    InfoBanner(.error, message: message, actionTitle: "Try again") {
                        Task { await viewModel.load() }
                    }
                }
                accountsCarousel
                quickActions
                askKoshBar
                if !viewModel.payAgain.isEmpty { payAgainRow }
                recentSection
            }
            .koshContentColumn()
            .padding(.vertical, screen.h(KoshSpacing.m))
        }
        .background(KoshColor.background)
        .navigationTitle(firstName.map { "\(viewModel.greeting), \($0)" } ?? viewModel.greeting)
        .refreshable { await viewModel.load() }
        // Runs each time Home appears (so balances are fresh after a payment)
        // and is cancelled when it goes away. Old data stays on screen meanwhile.
        .task { await viewModel.load() }
    }

    // MARK: - Sections

    private var accountsCarousel: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: screen.w(KoshSpacing.s)) {
                if viewModel.isFirstLoad {
                    AccountCard(accountName: "Savings", lastFour: "0000", balancePaise: 0, isHidden: false)
                        .redacted(reason: .placeholder)
                        .containerRelativeFrame(.horizontal)
                } else {
                    ForEach(Array(viewModel.accounts.enumerated()), id: \.element.id) { index, account in
                        accountCard(account, isMain: index == 0)
                            // With more than one account, leave room for the next to peek in.
                            .containerRelativeFrame(.horizontal) { width, _ in
                                viewModel.accounts.count > 1 ? width * 0.9 : width
                            }
                    }
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
        // Lets the next card peek out past the side margin.
        .scrollClipDisabled()
    }

    @ViewBuilder
    private func accountCard(_ account: Account, isMain: Bool) -> some View {
        // The gradient is only for the main account (docs/DESIGN.md §2).
        if isMain {
            BalanceCard(
                accountName: account.name,
                lastFour: account.lastFour,
                balancePaise: account.balance.paise,
                isHidden: $hideBalances
            )
        } else {
            AccountCard(
                accountName: account.name,
                lastFour: account.lastFour,
                balancePaise: account.balance.paise,
                isHidden: hideBalances
            )
        }
    }

    private var quickActions: some View {
        HStack(alignment: .top) {
            QuickActionButton("Send", systemImage: "arrow.up.right") { onNavigate(.pay) }
            QuickActionButton("Request", systemImage: "arrow.down.left") { onNavigate(.request) }
            QuickActionButton("Scan QR", systemImage: "qrcode.viewfinder") { onNavigate(.scanQR) }
            QuickActionButton("History", systemImage: "list.bullet.rectangle") { onNavigate(.transactions) }
        }
    }

    private var askKoshBar: some View {
        Button { onNavigate(.assistant) } label: {
            HStack(spacing: KoshSpacing.s) {
                Image(systemName: "sparkles")
                    .foregroundStyle(KoshColor.aiAccent)
                Text("Ask Kosh, e.g. \u{201C}How much did I spend on food?\u{201D}")
                    .font(KoshFont.subhead(screen))
                    .foregroundStyle(KoshColor.textSecondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .frame(minHeight: KoshSpacing.minTapTarget)
            .padding(.horizontal, KoshSpacing.m)
            .background(KoshColor.card, in: Capsule())
            .overlay(Capsule().strokeBorder(KoshColor.aiAccent.opacity(0.3)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Ask Kosh")
        .accessibilityHint("Opens the assistant")
    }

    private var payAgainRow: some View {
        VStack(alignment: .leading, spacing: screen.h(KoshSpacing.s)) {
            sectionHeader("Pay again")
            HStack(alignment: .top, spacing: screen.w(KoshSpacing.m)) {
                ForEach(viewModel.payAgain) { person in
                    Button { onNavigate(.person(person)) } label: {
                        VStack(spacing: KoshSpacing.xs) {
                            InitialsAvatar(name: person.name, size: screen.square(52))
                            Text(person.name.split(separator: " ").first.map(String.init) ?? person.name)
                                .font(KoshFont.caption(screen))
                                .foregroundStyle(KoshColor.textPrimary)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Pay \(person.name)")
                }
                // Keep avatars the same width when there are fewer than four.
                ForEach(viewModel.payAgain.count..<HomeViewModel.payAgainCount, id: \.self) { _ in
                    Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                }
            }
        }
    }

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: screen.h(KoshSpacing.s)) {
            HStack {
                sectionHeader("Recent")
                Spacer()
                Button("See all") { onNavigate(.transactions) }
                    .font(KoshFont.subhead(screen).weight(.semibold))
                    .foregroundStyle(KoshColor.primary)
                    .frame(minHeight: KoshSpacing.minTapTarget)
            }

            VStack(spacing: 0) {
                if viewModel.isFirstLoad {
                    ForEach(0..<3, id: \.self) { _ in
                        TransactionRow(title: "Loading name", subtitle: "Loading details", amountPaise: -10_000)
                    }
                    .redacted(reason: .placeholder)
                } else if viewModel.recentTransactions.isEmpty {
                    Text("No transactions yet. Money you send or receive shows up here.")
                        .font(KoshFont.subhead(screen))
                        .foregroundStyle(KoshColor.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, KoshSpacing.s)
                } else {
                    ForEach(viewModel.recentTransactions) { transaction in
                        Button { onNavigate(.person(transaction.counterparty)) } label: {
                            TransactionRow(
                                title: transaction.counterparty.name,
                                subtitle: viewModel.subtitle(for: transaction),
                                amountPaise: transaction.signedPaise,
                                isHidden: hideBalances
                            )
                        }
                        .buttonStyle(.plain)
                        if transaction.id != viewModel.recentTransactions.last?.id {
                            Divider().overlay(KoshColor.divider)
                        }
                    }
                }
            }
            .koshCard(padding: screen.w(KoshSpacing.m))
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(KoshFont.headline(screen))
            .foregroundStyle(KoshColor.textPrimary)
            .accessibilityAddTraits(.isHeader)
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        HomeView(
            getAccounts: GetAccountsUseCase(repository: PreviewData.accounts),
            getTransactions: GetTransactionsUseCase(repository: PreviewData.transactions)
        ) { _ in }
    }
}
#endif
