/// The backend sent a value the app doesn't understand, e.g. a new account kind.
struct MappingError: Error, Equatable {
    let field: String
    let value: String
}
