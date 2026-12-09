/// `GET /me`: the signed-in user.
public struct ProfileDTO: Codable, Equatable, Sendable {
    /// The Cognito `sub`.
    public let id: String
    public let name: String
    public let handle: String?
    public let phone: String?
}
