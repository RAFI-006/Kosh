import Foundation
import Observation
import Core
import Domain

/// Scan someone's Kosh code to pay them, or show yours to get paid.
@MainActor
@Observable
final class QRViewModel {
    enum Mode: String, CaseIterable, Identifiable {
        case scan = "Scan"
        case myCode = "My code"
        var id: Self { self }
    }

    var mode: Mode = .scan
    var typedCode = ""
    private(set) var isLookingUp = false
    private(set) var message: String?

    let me: Session?
    private let findPerson: FindPersonUseCase

    init(me: Session?, findPerson: FindPersonUseCase) {
        self.me = me
        self.findPerson = findPerson
    }

    /// Your own code, to show on screen.
    var myCode: PayCode? {
        me.map { PayCode(handle: $0.handle) }
    }

    /// Turns scanned or typed text into the person to pay, or explains why not.
    /// Never pays by itself: the Pay flow's review and Face ID come next.
    func person(for text: String) async -> Person? {
        guard !isLookingUp else { return nil }
        guard let code = PayCode(scanned: text) else {
            message = "That isn't a Kosh code. Ask them to open Kosh → Scan QR → My code."
            return nil
        }
        if code.handle == me?.handle {
            message = "That's your own code. Show it to someone so they can pay you."
            return nil
        }

        isLookingUp = true
        defer { isLookingUp = false }
        do {
            let found = try await findPerson.execute(query: code.handle)
            // Search matches names too; a code must match the handle exactly.
            guard let person = found.first(where: { $0.handle == code.handle }) else {
                message = "@\(code.handle) isn't one of your payees. Add them in Pay first."
                return nil
            }
            message = nil
            return person
        } catch {
            message = "We couldn't look up that code. Check your connection and try again."
            return nil
        }
    }
}
