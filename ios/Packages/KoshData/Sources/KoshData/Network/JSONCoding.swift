import Foundation

/// The one JSON setup shared by `APIClient` and `MockServer`, so both sides
/// of the mock speak exactly what the real backend speaks.
enum JSONCoding {
    static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    /// Accepts ISO 8601 dates with or without milliseconds:
    /// `2026-12-01T19:30:00Z` and `2026-12-01T19:30:00.123Z` (JavaScript's `toISOString()`).
    static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let text = try container.decode(String.self)
            if let date = try? Date(text, strategy: .iso8601) { return date }
            if let date = try? Date(text, strategy: .iso8601WithMilliseconds) { return date }
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Not an ISO 8601 date: \(text)"
            )
        }
        return decoder
    }
}

private extension ParseStrategy where Self == Date.ISO8601FormatStyle {
    static var iso8601WithMilliseconds: Date.ISO8601FormatStyle {
        Date.ISO8601FormatStyle(includingFractionalSeconds: true)
    }
}
