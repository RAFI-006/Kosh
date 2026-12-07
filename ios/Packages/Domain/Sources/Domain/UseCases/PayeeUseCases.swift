import Foundation

/// All your payees, A to Z.
public struct GetPayeesUseCase: Sendable {
    private let repository: any PayeeRepository

    public init(repository: any PayeeRepository) {
        self.repository = repository
    }

    public func execute() async throws -> [Person] {
        try await repository.payees().sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }
}

/// Adds a payee. The details were already checked by `NewPayee`; the
/// screen asks for Face ID before calling this.
public struct AddPayeeUseCase: Sendable {
    private let repository: any PayeeRepository

    public init(repository: any PayeeRepository) {
        self.repository = repository
    }

    public func execute(_ payee: NewPayee) async throws -> Person {
        try await repository.add(payee)
    }
}
