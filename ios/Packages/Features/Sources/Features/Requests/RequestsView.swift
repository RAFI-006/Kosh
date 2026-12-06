import SwiftUI
import Domain
import DesignSystem

public struct RequestsView: View {
    @Environment(\.koshScreen) private var screen
    @State private var viewModel: RequestsViewModel
    @State private var actions = RequestActionState()
    private let onSelectPerson: @MainActor (Person) -> Void

    public init(services: RequestServices, onSelectPerson: @escaping @MainActor (Person) -> Void) {
        _viewModel = State(initialValue: RequestsViewModel(services: services))
        self.onSelectPerson = onSelectPerson
    }

    public var body: some View {
        List {
            if let message = viewModel.errorMessage {
                InfoBanner(.error, message: message, actionTitle: "Try again") {
                    Task { await viewModel.load() }
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }

            if viewModel.isFirstLoad {
                Section {
                    ForEach(0..<3, id: \.self) { _ in
                        TransactionRow(title: "Loading name", subtitle: "Loading details", amountPaise: -10_000)
                    }
                }
                .redacted(reason: .placeholder)
            } else if viewModel.requests.isEmpty {
                ContentUnavailableView(
                    "No requests yet",
                    systemImage: "arrow.down.left.circle",
                    description: Text("Ask someone to pay you back, and it shows up here.")
                )
                .listRowBackground(Color.clear)
            } else {
                section("Waiting for you", viewModel.toPay)
                section("You asked", viewModel.waiting)
                section("Earlier", viewModel.settled)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(KoshColor.background)
        .navigationTitle("Requests")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            PrimaryButton("Request money", systemImage: "arrow.down.left") { actions.isAsking = true }
                .koshContentColumn()
                .padding(.vertical, KoshSpacing.s)
                .background(KoshColor.background)
        }
        .refreshable { await viewModel.load() }
        .task { await viewModel.load() }
        .requestActions(
            $actions,
            askPerson: nil,
            services: viewModel.services,
            onDecline: { await viewModel.decline($0) },
            onChange: { await viewModel.load() }
        )
    }

    @ViewBuilder
    private func section(_ title: String, _ requests: [PaymentRequest]) -> some View {
        if !requests.isEmpty {
            Section(title) {
                ForEach(requests) { request in row(request) }
            }
        }
    }

    private func row(_ request: PaymentRequest) -> some View {
        VStack(alignment: .leading, spacing: KoshSpacing.xs) {
            Button { onSelectPerson(request.counterparty) } label: {
                HStack(spacing: KoshSpacing.s) {
                    InitialsAvatar(name: request.counterparty.name, size: screen.square(40))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(request.counterparty.name)
                            .font(KoshFont.body(screen).weight(.medium))
                            .foregroundStyle(KoshColor.textPrimary)
                        Text("\(request.summary) · \(request.date.formatted(.relative(presentation: .named)))")
                            .font(KoshFont.subhead(screen))
                            .foregroundStyle(KoshColor.textSecondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: KoshSpacing.xs)
                    VStack(alignment: .trailing, spacing: KoshSpacing.xxs) {
                        AmountText(paise: request.amount.paise, size: screen.font(17))
                            .foregroundStyle(KoshColor.textPrimary)
                        if request.status != .pending {
                            RequestStatusChip(status: request.status)
                        }
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if request.direction == .incoming && request.status == .pending {
                HStack {
                    Spacer()
                    RequestResponseButtons(
                        request: request,
                        onPay: { actions.paying = request },
                        onDecline: { actions.declining = request }
                    )
                }
            }
        }
        .padding(.vertical, KoshSpacing.xxs)
    }
}
