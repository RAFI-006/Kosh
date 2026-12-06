import SwiftUI
import AI
import Core
import Domain
import DesignSystem

/// Chat with the assistant. Answers come as text plus cards built from
/// values the app loaded; payment drafts are confirmed right in the chat
/// with Face ID (docs/DESIGN.md §6).
public struct AssistantView: View {
    @Environment(\.koshScreen) private var screen
    @State private var viewModel: AssistantViewModel
    @FocusState private var isInputFocused: Bool
    private let onOpenScreen: @MainActor (AppScreen) -> Void

    public init(
        model: any ModelService,
        tools: AssistantTools,
        sendMoney: SendMoneyUseCase,
        requestMoney: RequestMoneyUseCase,
        authenticator: any UserAuthenticator,
        onOpenScreen: @escaping @MainActor (AppScreen) -> Void
    ) {
        _viewModel = State(initialValue: AssistantViewModel(
            model: model,
            tools: tools,
            sendMoney: sendMoney,
            requestMoney: requestMoney,
            authenticator: authenticator
        ))
        self.onOpenScreen = onOpenScreen
    }

    public var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: screen.h(KoshSpacing.m)) {
                    if viewModel.messages.isEmpty {
                        intro
                    }
                    ForEach(viewModel.messages) { message in
                        row(message).id(message.id)
                    }
                    if viewModel.isThinking {
                        thinking.id(Self.thinkingID)
                    }
                }
                .koshContentColumn()
                .padding(.vertical, screen.h(KoshSpacing.m))
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: viewModel.messages.count) {
                guard let last = viewModel.messages.last else { return }
                withAnimation { proxy.scrollTo(last.id, anchor: .top) }
            }
            .onChange(of: viewModel.isThinking) { _, thinking in
                if thinking { withAnimation { proxy.scrollTo(Self.thinkingID, anchor: .bottom) } }
            }
        }
        .background(KoshColor.background)
        .safeAreaInset(edge: .bottom) { inputBar }
        .navigationTitle("Assistant")
        .navigationBarTitleDisplayMode(.inline)
    }

    private static let thinkingID = "thinking"

    // MARK: - Messages

    @ViewBuilder
    private func row(_ message: AssistantViewModel.Message) -> some View {
        switch message.content {
        case .user(let text):
            HStack {
                Spacer(minLength: screen.w(48))
                Text(text)
                    .font(KoshFont.body(screen))
                    .foregroundStyle(KoshColor.onPrimaryContainer)
                    .padding(.horizontal, KoshSpacing.m)
                    .padding(.vertical, KoshSpacing.s)
                    .background(KoshColor.primaryContainer, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .accessibilityLabel("You said: \(text)")
            }
        case .assistant(let reply):
            AICard(label: viewModel.modelLabel) {
                Text(reply.text)
                    .font(KoshFont.body(screen))
                    .foregroundStyle(KoshColor.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(Array(reply.cards.enumerated()), id: \.offset) { _, card in
                    AssistantCardView(card: card, viewModel: viewModel, onOpenScreen: onOpenScreen)
                }
                if !reply.steps.isEmpty {
                    Text("Steps: \(reply.steps.joined(separator: " → "))")
                        .font(KoshFont.caption(screen).monospaced())
                        .foregroundStyle(KoshColor.textSecondary)
                        .accessibilityLabel("Steps: \(reply.steps.joined(separator: ", then "))")
                }
            }
        }
    }

    private var thinking: some View {
        HStack(spacing: KoshSpacing.xs) {
            ProgressView()
            Text("Thinking…")
                .font(KoshFont.subhead(screen))
                .foregroundStyle(KoshColor.textSecondary)
        }
        .padding(.leading, KoshSpacing.xs)
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: screen.h(KoshSpacing.m)) {
            AICard(label: viewModel.modelLabel) {
                Text("Hi! Ask about your money, or tell me who to pay. I'll prepare it; nothing moves until you confirm with Face ID.")
                    .font(KoshFont.body(screen))
                    .foregroundStyle(KoshColor.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("Try")
                .font(KoshFont.headline(screen))
                .foregroundStyle(KoshColor.textPrimary)
            ForEach(AssistantViewModel.suggestions, id: \.self) { suggestion in
                Button {
                    Task { await viewModel.ask(suggestion) }
                } label: {
                    Text(suggestion)
                        .font(KoshFont.subhead(screen))
                        .foregroundStyle(KoshColor.onAIAccentContainer)
                        .padding(.horizontal, KoshSpacing.m)
                        .frame(minHeight: KoshSpacing.minTapTarget)
                        .background(KoshColor.aiAccentContainer, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Input

    private var inputBar: some View {
        @Bindable var viewModel = viewModel
        return HStack(spacing: KoshSpacing.xs) {
            // Single line, so Return sends.
            TextField("Ask Kosh", text: $viewModel.input)
                .focused($isInputFocused)
                .submitLabel(.send)
                .onSubmit { Task { await viewModel.send() } }
                .padding(.horizontal, KoshSpacing.m)
                .padding(.vertical, KoshSpacing.s)
                .background(KoshColor.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(KoshColor.divider))
                .accessibilityIdentifier("assistantInput")

            Button {
                Task { await viewModel.send() }
            } label: {
                Image(systemName: "arrow.up")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(KoshColor.onPrimary)
                    .frame(width: KoshSpacing.minTapTarget, height: KoshSpacing.minTapTarget)
                    .background(KoshColor.brandGradient, in: Circle())
                    .opacity(viewModel.canSend ? 1 : 0.4)
            }
            .buttonStyle(.plain)
            .disabled(!viewModel.canSend)
            .accessibilityLabel("Send message")
        }
        .koshContentColumn()
        .padding(.vertical, KoshSpacing.xs)
        .background(KoshColor.background)
    }
}
