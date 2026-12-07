import SwiftUI
import Core
import Domain
import DesignSystem

/// The Pay tab: pick a payee → amount → review → confirm → receipt.
/// Owns its own navigation stack, so the flow's steps live in one view model.
public struct PayView: View {
    @State private var viewModel: PayViewModel
    private let onFinish: @MainActor () -> Void

    /// - Parameters:
    ///   - payee: Start on the amount step for this person, e.g. from their page.
    ///   - onFinish: Called after "Done" on the receipt, e.g. to go back Home.
    public init(
        findPerson: FindPersonUseCase,
        getPayees: GetPayeesUseCase,
        addPayee: AddPayeeUseCase,
        getAccounts: GetAccountsUseCase,
        sendMoney: SendMoneyUseCase,
        authenticator: any UserAuthenticator,
        payee: Person? = nil,
        onFinish: @escaping @MainActor () -> Void
    ) {
        _viewModel = State(initialValue: PayViewModel(
            findPerson: findPerson,
            getPayees: getPayees,
            addPayee: addPayee,
            getAccounts: getAccounts,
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

// MARK: - Pick a payee

struct PayFindPersonView: View {
    @Environment(\.koshScreen) private var screen
    @Bindable var viewModel: PayViewModel
    @State private var isAddingPayee = false

    var body: some View {
        List {
            if let message = viewModel.searchError {
                InfoBanner(.error, message: message)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
            }

            if viewModel.isQueryEmpty {
                if let message = viewModel.payeesError {
                    InfoBanner(.error, message: message)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                }
                Section {
                    addPayeeRow
                }
                if viewModel.hasLoaded && viewModel.payees.isEmpty && viewModel.payeesError == nil {
                    Text("No payees yet. Add someone's bank account to pay them.")
                        .font(KoshFont.subhead(screen))
                        .foregroundStyle(KoshColor.textSecondary)
                        .listRowBackground(Color.clear)
                } else if !viewModel.payees.isEmpty {
                    Section("Your payees") { people(viewModel.payees) }
                }
            } else if viewModel.results.isEmpty && viewModel.searchedQuery == viewModel.query {
                ContentUnavailableView(
                    "Not one of your payees",
                    systemImage: "person.crop.circle.badge.questionmark",
                    description: Text("Check the name, or add them as a payee.")
                )
                .listRowBackground(Color.clear)
                Section { addPayeeRow }
            } else {
                Section("Payees") { people(viewModel.results) }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(KoshColor.background)
        .navigationTitle("Pay")
        .searchable(
            text: $viewModel.query,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "Search your payees"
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
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { isAddingPayee = true } label: {
                    Image(systemName: "person.badge.plus")
                }
                .accessibilityLabel("Add payee")
            }
        }
        .sheet(isPresented: $isAddingPayee) {
            AddPayeeView(addPayee: viewModel.addPayee, authenticator: viewModel.authenticator) { payee in
                viewModel.added(payee)
            }
        }
    }

    private var addPayeeRow: some View {
        Button { isAddingPayee = true } label: {
            Label("Add payee", systemImage: "plus.circle.fill")
                .font(KoshFont.body(screen).weight(.medium))
                .foregroundStyle(KoshColor.primary)
        }
        .accessibilityIdentifier("addPayeeRow")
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
                        Text(person.detail)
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
            .accessibilityHint("Pay \(person.detail)")
            .accessibilityAddTraits(.isButton)
        }
    }
}

#if DEBUG
#Preview {
    PayView(
        findPerson: FindPersonUseCase(repository: PreviewData.people),
        getPayees: GetPayeesUseCase(repository: PreviewData.payees),
        addPayee: AddPayeeUseCase(repository: PreviewData.payees),
        getAccounts: GetAccountsUseCase(repository: PreviewData.accounts),
        sendMoney: SendMoneyUseCase(repository: PreviewData.transfers),
        authenticator: ApprovingAuthenticator()
    ) {}
}
#endif
