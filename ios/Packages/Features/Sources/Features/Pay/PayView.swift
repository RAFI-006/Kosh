import SwiftUI
import Core
import Domain
import DesignSystem

/// The Pay tab: find person → amount → review → confirm → receipt.
/// Owns its own navigation stack, so the flow's steps live in one view model.
public struct PayView: View {
    @State private var viewModel: PayViewModel
    private let onFinish: @MainActor () -> Void

    /// - Parameters:
    ///   - payee: Start on the amount step for this person, e.g. from their page.
    ///   - onFinish: Called after "Done" on the receipt, e.g. to go back Home.
    public init(
        findPerson: FindPersonUseCase,
        getAccounts: GetAccountsUseCase,
        getTransactions: GetTransactionsUseCase,
        sendMoney: SendMoneyUseCase,
        authenticator: any UserAuthenticator,
        payee: Person? = nil,
        onFinish: @escaping @MainActor () -> Void
    ) {
        _viewModel = State(initialValue: PayViewModel(
            findPerson: findPerson,
            getAccounts: getAccounts,
            getTransactions: getTransactions,
            sendMoney: sendMoney,
            authenticator: authenticator,
            payee: payee
        ))
        self.onFinish = onFinish
    }

    public var body: some View {
        @Bindable var viewModel = viewModel

        NavigationStack(path: $viewModel.path) {
            PayFindPersonView(viewModel: viewModel)
                .navigationDestination(for: PayViewModel.Step.self) { step in
                    switch step {
                    case .amount: PayAmountView(viewModel: viewModel)
                    case .review: PayReviewView(viewModel: viewModel)
                    }
                }
        }
        // Full screen and not swipeable: the only way out is "Done".
        .fullScreenCover(item: $viewModel.receipt) { transaction in
            PayReceiptView(transaction: transaction, fromAccount: viewModel.fromAccount) {
                viewModel.reset()
                onFinish()
            }
        }
    }
}

// MARK: - Find person

struct PayFindPersonView: View {
    @Environment(\.koshScreen) private var screen
    @Bindable var viewModel: PayViewModel

    var body: some View {
        List {
            if let message = viewModel.searchError {
                InfoBanner(.error, message: message)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
            }

            if viewModel.isQueryEmpty {
                if viewModel.recentPeople.isEmpty {
                    Text("Search by name, @handle or phone number.")
                        .font(KoshFont.subhead(screen))
                        .foregroundStyle(KoshColor.textSecondary)
                        .listRowBackground(Color.clear)
                } else {
                    Section("Recent") { people(viewModel.recentPeople) }
                }
            } else if viewModel.results.isEmpty && viewModel.searchedQuery == viewModel.query {
                ContentUnavailableView(
                    "No one found",
                    systemImage: "person.crop.circle.badge.questionmark",
                    description: Text("Try a name, @handle or phone number.")
                )
                .listRowBackground(Color.clear)
            } else {
                Section("People") { people(viewModel.results) }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(KoshColor.background)
        .navigationTitle("Pay")
        .searchable(
            text: $viewModel.query,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "Name, @handle or phone"
        )
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        // Restarts on every keystroke, cancelling the last one: a debounce
        // with no timer to manage.
        .task(id: viewModel.query) {
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            await viewModel.search()
        }
        .task { await viewModel.load() }
    }

    private func people(_ list: [Person]) -> some View {
        ForEach(list) { person in
            Button { viewModel.select(person) } label: {
                HStack(spacing: KoshSpacing.s) {
                    InitialsAvatar(name: person.name, size: screen.square(40))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(person.name)
                            .font(KoshFont.body(screen).weight(.medium))
                            .foregroundStyle(KoshColor.textPrimary)
                        Text("@\(person.handle)")
                            .font(KoshFont.subhead(screen))
                            .foregroundStyle(KoshColor.textSecondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(KoshColor.textSecondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(person.name)
            .accessibilityHint("Pay @\(person.handle)")
            .accessibilityAddTraits(.isButton)
        }
    }
}

#if DEBUG
#Preview {
    PayView(
        findPerson: FindPersonUseCase(repository: PreviewData.people),
        getAccounts: GetAccountsUseCase(repository: PreviewData.accounts),
        getTransactions: GetTransactionsUseCase(repository: PreviewData.transactions),
        sendMoney: SendMoneyUseCase(repository: PreviewData.transfers),
        authenticator: ApprovingAuthenticator()
    ) {}
}
#endif
