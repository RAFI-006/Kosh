import SwiftUI
import Domain
import DesignSystem

public struct TransactionsView: View {
    @Environment(\.koshScreen) private var screen
    @AppStorage(KoshSettingsKey.hideBalances) private var hideBalances = false
    @State private var viewModel: TransactionsViewModel
    private let onSelectPerson: @MainActor (Person) -> Void

    public init(getTransactions: GetTransactionsUseCase, onSelectPerson: @escaping @MainActor (Person) -> Void) {
        _viewModel = State(initialValue: TransactionsViewModel(getTransactions: getTransactions))
        self.onSelectPerson = onSelectPerson
    }

    public var body: some View {
        // `@Bindable` turns the view model's properties into bindings
        // (`$viewModel.filter`) for the picker and search field.
        @Bindable var viewModel = viewModel

        List {
            Picker("Show", selection: $viewModel.filter) {
                ForEach(TransactionsViewModel.Filter.allCases) { filter in
                    Text(filter.rawValue).tag(filter)
                }
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())

            if let message = viewModel.errorMessage {
                InfoBanner(.error, message: message, actionTitle: "Try again") {
                    Task {
                        if viewModel.transactions.isEmpty { await viewModel.refresh() } else { await viewModel.loadMore() }
                    }
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }

            content
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .scrollContentBackground(.hidden)
        .background(KoshColor.background)
        .navigationTitle("Transactions")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $viewModel.searchText, prompt: "Name, @handle or note")
        .refreshable { await viewModel.refresh() }
        .task {
            if viewModel.isFirstLoad { await viewModel.refresh() }
        }
    }

    @ViewBuilder
    private var content: some View {
        let sections = viewModel.sections

        if viewModel.isFirstLoad {
            Section {
                ForEach(0..<6, id: \.self) { _ in
                    TransactionRow(title: "Loading name", subtitle: "Loading details", amountPaise: -10_000)
                }
            }
            .redacted(reason: .placeholder)
        } else if sections.isEmpty && !viewModel.hasMore {
            emptyState
                .listRowBackground(Color.clear)
        } else {
            ForEach(sections) { section in
                Section(section.title) {
                    ForEach(section.transactions) { transaction in
                        Button { onSelectPerson(transaction.counterparty) } label: {
                            TransactionRow(
                                title: transaction.counterparty.name,
                                subtitle: viewModel.subtitle(for: transaction),
                                amountPaise: transaction.signedPaise,
                                isHidden: hideBalances
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }

        // Loads the next page whenever the end of the list scrolls into view.
        // `id` restarts the task after each page, in case the end is still visible.
        if viewModel.hasMore && !viewModel.isFirstLoad && viewModel.errorMessage == nil {
            HStack {
                Spacer()
                ProgressView()
                Spacer()
            }
            .listRowBackground(Color.clear)
            .task(id: viewModel.transactions.count) { await viewModel.loadMore() }
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if viewModel.isSearching {
            ContentUnavailableView.search(text: viewModel.searchText)
        } else if viewModel.filter != .all {
            ContentUnavailableView(
                viewModel.filter == .moneyIn ? "No money in yet" : "No money out yet",
                systemImage: "line.3.horizontal.decrease.circle",
                description: Text("Try All to see everything.")
            )
        } else {
            ContentUnavailableView(
                "No transactions yet",
                systemImage: "list.bullet.rectangle",
                description: Text("Money you send or receive shows up here.")
            )
        }
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        TransactionsView(getTransactions: GetTransactionsUseCase(repository: PreviewData.transactions)) { _ in }
    }
}
#endif
