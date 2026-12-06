import SwiftUI
import Domain
import DesignSystem

/// Chat-style history with one person: what you sent (right), what they
/// sent (left), and requests both ways, with Pay and Request at the bottom.
public struct PersonView: View {
    @Environment(\.koshScreen) private var screen
    @AppStorage(KoshSettingsKey.hideBalances) private var hideBalances = false
    @State private var viewModel: PersonViewModel
    @State private var actions = RequestActionState()
    private let onPay: @MainActor (Person) -> Void

    /// - Parameter onPay: Opens the Pay flow with this person already chosen.
    public init(
        person: Person,
        getActivity: GetPersonActivityUseCase,
        services: RequestServices,
        onPay: @escaping @MainActor (Person) -> Void
    ) {
        _viewModel = State(initialValue: PersonViewModel(person: person, getActivity: getActivity, services: services))
        self.onPay = onPay
    }

    public var body: some View {
        ScrollView {
            LazyVStack(spacing: screen.h(KoshSpacing.s)) {
                header
                if let message = viewModel.errorMessage {
                    InfoBanner(.error, message: message, actionTitle: "Try again") {
                        Task { await viewModel.load() }
                    }
                }
                if viewModel.isFirstLoad {
                    ProgressView().padding(.top, KoshSpacing.xl)
                } else if viewModel.activity.isEmpty {
                    Text("Nothing with \(viewModel.person.name) yet. Pay or request to get started.")
                        .font(KoshFont.subhead(screen))
                        .foregroundStyle(KoshColor.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.top, KoshSpacing.l)
                } else {
                    ForEach(viewModel.sections) { section in
                        Text(section.title)
                            .font(KoshFont.caption(screen).weight(.semibold))
                            .foregroundStyle(KoshColor.textSecondary)
                            .padding(.top, KoshSpacing.xs)
                            .accessibilityAddTraits(.isHeader)
                        ForEach(section.items) { item in bubble(item) }
                    }
                }
            }
            .koshContentColumn()
            .padding(.vertical, screen.h(KoshSpacing.m))
        }
        // Like a chat: open at the newest message.
        .defaultScrollAnchor(.bottom)
        .background(KoshColor.background)
        .navigationTitle(viewModel.person.name)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: KoshSpacing.s) {
                SecondaryButton("Request") { actions.isAsking = true }
                    .accessibilityIdentifier("personRequest")
                PrimaryButton("Pay", systemImage: "arrow.up.right") { onPay(viewModel.person) }
                    .accessibilityIdentifier("personPay")
            }
            .koshContentColumn()
            .padding(.vertical, KoshSpacing.s)
            .background(KoshColor.background)
        }
        .refreshable { await viewModel.load() }
        .task { await viewModel.load() }
        .requestActions(
            $actions,
            askPerson: viewModel.person,
            services: viewModel.services,
            onDecline: { await viewModel.decline($0) },
            onChange: { await viewModel.load() }
        )
    }

    private var header: some View {
        VStack(spacing: KoshSpacing.xs) {
            InitialsAvatar(name: viewModel.person.name, size: screen.square(64))
            Text("@\(viewModel.person.handle)")
                .font(KoshFont.subhead(screen))
                .foregroundStyle(KoshColor.textSecondary)
            if !viewModel.isFirstLoad, !hideBalances, viewModel.netPaise != 0 {
                Text(viewModel.netPaise > 0
                     ? "They've paid you \(KoshMoney.string(paise: viewModel.netPaise)) more"
                     : "You've paid \(KoshMoney.string(paise: -viewModel.netPaise)) more")
                    .font(KoshFont.caption(screen))
                    .foregroundStyle(KoshColor.textSecondary)
            }
        }
        .padding(.bottom, KoshSpacing.s)
    }

    @ViewBuilder
    private func bubble(_ item: PersonActivity) -> some View {
        switch item {
        case .transaction(let transaction):
            let mine = transaction.direction == .sent
            ChatBubble(isMine: mine) {
                VStack(alignment: mine ? .trailing : .leading, spacing: KoshSpacing.xxs) {
                    AmountText(paise: transaction.amount.paise, size: screen.font(22), weight: .bold, isHidden: hideBalances)
                    if let note = transaction.note {
                        Text(note).font(KoshFont.subhead(screen))
                    }
                    Text("\(mine ? "You paid" : "Paid you") · \(viewModel.time(of: transaction.date))")
                        .font(KoshFont.caption(screen))
                        .opacity(0.7)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                "\(mine ? "You paid" : "\(viewModel.person.name) paid you") "
                + (hideBalances ? "an amount" : KoshMoney.spoken(paise: transaction.amount.paise))
                + (transaction.note.map { ", for \($0)" } ?? "")
            )

        case .request(let request):
            let mine = request.direction == .outgoing
            ChatBubble(isMine: mine, isRequest: true) {
                VStack(alignment: mine ? .trailing : .leading, spacing: KoshSpacing.xs) {
                    Text(mine ? "You requested" : "Requested from you")
                        .font(KoshFont.caption(screen).weight(.semibold))
                        .opacity(0.7)
                    AmountText(paise: request.amount.paise, size: screen.font(22), weight: .bold)
                    if let note = request.note {
                        Text(note).font(KoshFont.subhead(screen))
                    }
                    HStack(spacing: KoshSpacing.xs) {
                        RequestStatusChip(status: request.status)
                        Text(viewModel.time(of: request.date))
                            .font(KoshFont.caption(screen))
                            .opacity(0.7)
                    }
                    if !mine && request.status == .pending {
                        RequestResponseButtons(
                            request: request,
                            onPay: { actions.paying = request },
                            onDecline: { actions.declining = request }
                        )
                    }
                }
            }
        }
    }
}

/// Right-aligned tinted bubble for you, left-aligned white one for them.
/// Requests get a dashed edge: money asked for, not money moved.
private struct ChatBubble<Content: View>: View {
    let isMine: Bool
    var isRequest = false
    @ViewBuilder let content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: KoshSpacing.cardRadius, style: .continuous)
        HStack {
            if isMine { Spacer(minLength: 48) }
            content
                .foregroundStyle(isMine ? KoshColor.onPrimaryContainer : KoshColor.textPrimary)
                .padding(KoshSpacing.m)
                .background(isMine ? KoshColor.primaryContainer : KoshColor.card, in: shape)
                .overlay {
                    if isRequest {
                        shape.strokeBorder(KoshColor.textSecondary.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                    }
                }
                .shadow(color: .black.opacity(isMine ? 0 : 0.04), radius: 6, y: 2)
            if !isMine { Spacer(minLength: 48) }
        }
    }
}
