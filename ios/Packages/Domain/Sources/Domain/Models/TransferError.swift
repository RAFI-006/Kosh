/// Why the backend refused a payment. In both cases nothing was deducted.
///
/// Anything else thrown by `SendMoneyUseCase` (no network, timeout, server
/// fault) means the outcome is unknown: retry with the same `TransferDraft`,
/// whose id stops it paying twice.
public enum TransferError: Error, Equatable, Sendable {
    /// Not enough balance in the chosen account.
    case insufficientFunds
    /// Refused for another reason; `message` is safe to show.
    case rejected(message: String)
}
