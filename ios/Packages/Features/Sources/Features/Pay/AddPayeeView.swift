import SwiftUI
import Observation
import Core
import Domain
import DesignSystem

/// Adds a payee: name, account number (typed twice) and IFSC.
///
/// Errors show next to each field after the first tap on Save, not while
/// typing. Saving asks for Face ID first: a new payee is where most fraud
/// starts, so banks never add one on a tap alone.
@MainActor
@Observable
final class AddPayeeViewModel {
    var name = "" {
        didSet { if name.count > PayeeRules.nameLength.upperBound { name = String(name.prefix(PayeeRules.nameLength.upperBound)) } }
    }
    var accountNumber = "" {
        didSet { let clean = Self.digits(accountNumber); if clean != accountNumber { accountNumber = clean } }
    }
    var confirmAccountNumber = "" {
        didSet { let clean = Self.digits(confirmAccountNumber); if clean != confirmAccountNumber { confirmAccountNumber = clean } }
    }
    var ifsc = "" {
        didSet { let clean = Self.ifscCharacters(ifsc); if clean != ifsc { ifsc = clean } }
    }

    /// Turned on by the first Save, so empty fields aren't red from the start.
    private(set) var showsErrors = false
    private(set) var isSaving = false
    private(set) var saveError: String?

    private let addPayee: AddPayeeUseCase
    private let authenticator: any UserAuthenticator

    init(addPayee: AddPayeeUseCase, authenticator: any UserAuthenticator) {
        self.addPayee = addPayee
        self.authenticator = authenticator
    }

    var nameError: String? { error(PayeeRules.nameError(name)) }
    var accountNumberError: String? { error(PayeeRules.accountNumberError(accountNumber)) }
    var confirmError: String? { error(PayeeRules.confirmError(accountNumber, confirmAccountNumber)) }
    var ifscError: String? { error(PayeeRules.ifscError(ifsc)) }

    /// Checks the details, asks for Face ID, then adds. Returns the new
    /// payee, or `nil` if something stopped it (the reason is on screen).
    func save() async -> Person? {
        guard !isSaving else { return nil }
        showsErrors = true
        saveError = nil
        let payee: NewPayee
        do {
            payee = try NewPayee(name: name, accountNumber: accountNumber, confirmAccountNumber: confirmAccountNumber, ifsc: ifsc)
        } catch {
            return nil
        }

        isSaving = true
        defer { isSaving = false }
        switch await authenticator.authenticate(reason: "Add \(payee.name) as a payee") {
        case .approved:
            break
        case .cancelled:
            return nil
        case .failed(let message):
            saveError = message
            return nil
        }

        do {
            return try await addPayee.execute(payee)
        } catch TransferError.rejected(let message) {
            saveError = message
        } catch {
            saveError = "We couldn't add the payee. Check your connection and try again."
        }
        return nil
    }

    private func error(_ error: PayeeError?) -> String? {
        showsErrors ? error?.message : nil
    }

    private static func digits(_ text: String) -> String {
        String(text.filter { $0.isASCII && $0.isNumber }.prefix(PayeeRules.accountNumberLength.upperBound))
    }

    private static func ifscCharacters(_ text: String) -> String {
        String(text.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }.prefix(11))
    }
}

struct AddPayeeView: View {
    @Environment(\.koshScreen) private var screen
    @Environment(\.dismiss) private var dismiss
    @State private var viewModel: AddPayeeViewModel
    private let onAdded: @MainActor (Person) -> Void

    init(addPayee: AddPayeeUseCase, authenticator: any UserAuthenticator, onAdded: @escaping @MainActor (Person) -> Void) {
        _viewModel = State(initialValue: AddPayeeViewModel(addPayee: addPayee, authenticator: authenticator))
        self.onAdded = onAdded
    }

    var body: some View {
        @Bindable var viewModel = viewModel

        NavigationStack {
            Form {
                Section {
                    field("Name on their bank account", text: $viewModel.name, error: viewModel.nameError, id: "payeeName")
                        .textContentType(.name)
                        .textInputAutocapitalization(.words)
                } header: {
                    Text("Payee")
                }

                Section {
                    field("Account number", text: $viewModel.accountNumber, error: viewModel.accountNumberError, id: "payeeAccountNumber")
                        .keyboardType(.numberPad)
                    field("Re-enter account number", text: $viewModel.confirmAccountNumber, error: viewModel.confirmError, id: "payeeConfirmAccountNumber")
                        .keyboardType(.numberPad)
                    field("IFSC, e.g. HDFC0001234", text: $viewModel.ifsc, error: viewModel.ifscError, id: "payeeIFSC")
                        .textInputAutocapitalization(.characters)
                } header: {
                    Text("Bank account")
                } footer: {
                    Text("IFSC is on their cheque book or passbook. You'll confirm with Face ID.")
                }

                if let message = viewModel.saveError {
                    Section {
                        InfoBanner(.error, message: message)
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets())
                    }
                }
            }
            .autocorrectionDisabled()
            .scrollContentBackground(.hidden)
            .background(KoshColor.background)
            .navigationTitle("Add payee")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(viewModel.isSaving)
                }
            }
            .safeAreaInset(edge: .bottom) {
                PrimaryButton("Save payee", systemImage: "faceid", isLoading: viewModel.isSaving) {
                    Task {
                        if let payee = await viewModel.save() {
                            onAdded(payee)
                            dismiss()
                        }
                    }
                }
                .koshContentColumn()
                .padding(.vertical, KoshSpacing.s)
                .background(KoshColor.background)
            }
            .interactiveDismissDisabled(viewModel.isSaving)
        }
    }

    private func field(_ placeholder: String, text: Binding<String>, error: String?, id: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            TextField(placeholder, text: text)
                .font(KoshFont.body(screen))
                .accessibilityIdentifier(id)
            if let error {
                Text(error)
                    .font(KoshFont.caption(screen))
                    .foregroundStyle(KoshColor.error)
            }
        }
    }
}

#if DEBUG
#Preview {
    AddPayeeView(addPayee: AddPayeeUseCase(repository: PreviewData.payees), authenticator: ApprovingAuthenticator()) { _ in }
}
#endif
