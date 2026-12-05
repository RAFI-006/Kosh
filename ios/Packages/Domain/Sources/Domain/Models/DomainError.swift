/// Rules the app checks before anything reaches the network.
public enum DomainError: Error, Equatable, Sendable {
    case amountNotPositive
}
