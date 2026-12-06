import SwiftUI

/// A circle with someone's initials, tinted the same way every time for the same name.
public struct InitialsAvatar: View {
    private let name: String
    private let size: CGFloat

    public init(name: String, size: CGFloat = 44) {
        self.name = name
        self.size = size
    }

    public var body: some View {
        let tint = Self.palette[Self.stableIndex(for: name, count: Self.palette.count)]
        Text(Self.initials(of: name))
            .font(.system(size: size * 0.38, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(tint.opacity(0.12), in: Circle())
            .accessibilityHidden(true)
    }

    private static let palette: [Color] = [
        KoshColor.royalBlue, KoshColor.teal, KoshColor.aiAccent, KoshColor.warning, KoshColor.success,
    ]

    /// "Amit Shah" → "AS", "priya" → "P".
    nonisolated static func initials(of name: String) -> String {
        name.split(separator: " ")
            .prefix(2)
            .compactMap(\.first)
            .map { String($0).uppercased() }
            .joined()
    }

    /// `String.hashValue` changes every launch, so add up the scalars instead.
    nonisolated static func stableIndex(for name: String, count: Int) -> Int {
        Int(name.unicodeScalars.reduce(UInt32(0)) { $0 &+ $1.value } % UInt32(count))
    }
}

#Preview {
    HStack {
        InitialsAvatar(name: "Amit Shah")
        InitialsAvatar(name: "Priya Nair")
        InitialsAvatar(name: "Rahul Verma", size: 56)
    }
}
