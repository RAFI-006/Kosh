import SwiftUI

/// Spacing and shape values from docs/DESIGN.md §4.
///
/// These are design values for the 390 pt frame. Scale them with
/// `KoshScreen` (`screen.w(_:)`, `screen.h(_:)`) where size matters.
public enum KoshSpacing {
    public static let xxs: CGFloat = 4
    public static let xs: CGFloat = 8
    public static let s: CGFloat = 12
    public static let m: CGFloat = 16
    public static let l: CGFloat = 24
    public static let xl: CGFloat = 32

    /// Corner radius of cards.
    public static let cardRadius: CGFloat = 20
    /// Corner radius of buttons.
    public static let buttonRadius: CGFloat = 14
    /// Smallest tap target, per Apple's guidelines.
    public static let minTapTarget: CGFloat = 44
}

public extension View {
    /// White card with the Kosh corner radius and soft shadow (y 4, blur 16, 6% black).
    func koshCard(padding: CGFloat = KoshSpacing.m) -> some View {
        self
            .padding(padding)
            .background(
                KoshColor.card,
                in: RoundedRectangle(cornerRadius: KoshSpacing.cardRadius, style: .continuous)
            )
            .shadow(color: .black.opacity(0.06), radius: 8, y: 4)
    }
}
