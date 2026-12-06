import SwiftUI
import Observation
import Domain
import DesignSystem

/// Asks someone to pay you: pick a person (unless given one), an amount, a note.
/// No money moves, so there's no Face ID step.
@MainActor
@Observable
final class RequestFormViewModel {
    static let noteLimit = 50

    /// Set when opened from a person's page; then the person can't be changed.
    let fixedPerson: Person?
    private(set) var person: Person?

    var query = ""
    private(set) var results: [Person] = []

    var amountText = ""
    var note = "" {
        didSet { if note.count > Self.noteLimit { note = String(note.prefix(Self.noteLimit)) } }
    }

    private(set) var isSending = false
    private(set) var errorMessage: String?
    private(set) var created: PaymentRequest?

    private let services: RequestServices

    init(person: Person?, services: RequestServices) {
        fixedPerson = person
        self.person = person
        self.services = services
    }

    func search() async {
        let query = query
        let found = (try? await services.findPerson.execute(query: query)) ?? []
        guard query == self.query else { return }
        results = found
    }

    func choose(_ person: Person) { self.person = person }

    func changePerson() {
        guard fixedPerson == nil else { return }
        person = nil
    }

    var amountError: String? { AmountRules.error(for: amountText) }

    var canSend: Bool {
        person != nil && (KoshMoney.paise(from: amountText) ?? 0) > 0 && amountError == nil && !isSending
    }

    func send() async {
        guard canSend, let person, let paise = KoshMoney.paise(from: amountText) else { return }
        isSending = true
        errorMessage = nil
        do {
            created = try await services.requestMoney.execute(from: person, amount: Money(paise: paise), note: note)
        } catch TransferError.rejected(let message) {
            errorMessage = message
        } catch {
            errorMessage = "We couldn't send the request. Check your connection and try again."
        }
        isSending = false
    }
}

struct RequestMoneySheet: View {
    @Environment(\.koshScreen) private var screen
    @Environment(\.dismiss) private var dismiss
    @State private var viewModel: RequestFormViewModel

    init(person: Person?, services: RequestServices) {
        _viewModel = State(initialValue: RequestFormViewModel(person: person, services: services))
    }

    var body: some View {
        NavigationStack {
            Group {
                if let created = viewModel.created {
                    RequestDoneView(
                        title: "Request sent",
                        paise: created.amount.paise,
                        detail: "We've asked \(created.counterparty.name) to pay you."
                    ) { dismiss() }
                } else if viewModel.person == nil {
                    personPicker
                } else {
                    form
                }
            }
            .background(KoshColor.background)
            .navigationTitle(viewModel.created == nil ? "Request money" : "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if viewModel.created == nil {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                }
            }
        }
    }

    private var personPicker: some View {
        @Bindable var viewModel = viewModel
        return List(viewModel.results) { person in
            Button { viewModel.choose(person) } label: {
                HStack(spacing: KoshSpacing.s) {
                    InitialsAvatar(name: person.name, size: screen.square(40))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(person.name).foregroundStyle(KoshColor.textPrimary)
                        Text("@\(person.handle)")
                            .font(KoshFont.subhead(screen))
                            .foregroundStyle(KoshColor.textSecondary)
                    }
                }
            }
            .accessibilityLabel(person.name)
        }
        .overlay {
            if viewModel.results.isEmpty {
                ContentUnavailableView(
                    "Who should pay you?",
                    systemImage: "person.crop.circle.badge.plus",
                    description: Text("Search by name, @handle or phone number.")
                )
            }
        }
        .scrollContentBackground(.hidden)
        .searchable(text: $viewModel.query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Name, @handle or phone")
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .task(id: viewModel.query) {
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            await viewModel.search()
        }
    }

    private var form: some View {
        @Bindable var viewModel = viewModel
        return ScrollView {
            VStack(spacing: screen.h(KoshSpacing.l)) {
                if let person = viewModel.person {
                    VStack(spacing: KoshSpacing.xs) {
                        PayeeHeader(person: person)
                        if viewModel.fixedPerson == nil {
                            Button("Change") { viewModel.changePerson() }
                                .font(KoshFont.subhead(screen).weight(.semibold))
                                .foregroundStyle(KoshColor.primary)
                        }
                    }
                }
                AmountEntryField(text: $viewModel.amountText, error: viewModel.amountError, hint: nil)
                NoteField(text: $viewModel.note, limit: RequestFormViewModel.noteLimit, placeholder: "What's it for? (optional)")
                if let message = viewModel.errorMessage {
                    InfoBanner(.error, message: message)
                }
            }
            .koshContentColumn()
            .padding(.vertical, screen.h(KoshSpacing.l))
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            PrimaryButton("Send request", isLoading: viewModel.isSending) {
                Task { await viewModel.send() }
            }
            .disabled(!viewModel.canSend && !viewModel.isSending)
            .koshContentColumn()
            .padding(.vertical, KoshSpacing.s)
            .background(KoshColor.background)
        }
    }
}
