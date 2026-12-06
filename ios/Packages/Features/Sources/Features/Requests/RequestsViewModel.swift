import Foundation
import Observation
import Domain

/// Every request, split into what you need to answer, what you're waiting
/// on, and what's settled.
@MainActor
@Observable
final class RequestsViewModel {
    private(set) var requests: [PaymentRequest] = []
    private(set) var isFirstLoad = true
    private(set) var errorMessage: String?

    let services: RequestServices

    init(services: RequestServices) {
        self.services = services
    }

    /// Someone asked you; you haven't answered.
    var toPay: [PaymentRequest] {
        requests.filter { $0.direction == .incoming && $0.status == .pending }
    }

    /// You asked; they haven't answered.
    var waiting: [PaymentRequest] {
        requests.filter { $0.direction == .outgoing && $0.status == .pending }
    }

    /// Paid or declined, either way.
    var settled: [PaymentRequest] {
        requests.filter { $0.status != .pending }
    }

    func load() async {
        do {
            requests = try await services.getRequests.execute()
            errorMessage = nil
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = "We couldn't load your requests. Check your connection and try again."
        }
        isFirstLoad = false
    }

    func decline(_ request: PaymentRequest) async {
        do {
            _ = try await services.declineRequest.execute(request)
            errorMessage = nil
        } catch TransferError.rejected(let message) {
            errorMessage = message
        } catch {
            errorMessage = "We couldn't decline the request. Try again."
        }
        await load()
    }
}
