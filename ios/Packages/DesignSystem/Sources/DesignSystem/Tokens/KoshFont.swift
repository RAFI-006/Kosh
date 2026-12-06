import SwiftUI

/// Type styles from docs/DESIGN.md §3, on SF Pro.
///
/// Each style is tied to a Dynamic Type text style, so it grows with the
/// user's text size setting. `screen` adds the gentle per-device scale.
public enum KoshFont {
    /// 34 Bold, tabular digits. The main balance.
    public static func balance(_ screen: KoshScreen) -> Font {
        .system(size: screen.font(34), weight: .bold).monospacedDigit()
    }

    /// 28 Bold. Screen titles.
    public static func title(_ screen: KoshScreen) -> Font {
        .system(size: screen.font(28), weight: .bold)
    }

    /// 17 Semibold. Card titles, section headers.
    public static func headline(_ screen: KoshScreen) -> Font {
        .system(size: screen.font(17), weight: .semibold)
    }

    /// 17 Regular. Normal text.
    public static func body(_ screen: KoshScreen) -> Font {
        .system(size: screen.font(17))
    }

    /// 15 Regular. List row details.
    public static func subhead(_ screen: KoshScreen) -> Font {
        .system(size: screen.font(15))
    }

    /// 12 Regular. Dates, small labels.
    public static func caption(_ screen: KoshScreen) -> Font {
        .system(size: screen.font(12))
    }
}
