import SwiftUI

/// Responsive sizing for every Kosh screen.
///
/// The Stitch designs are drawn on a 390 × 844 pt iPhone frame. `KoshScreen`
/// scales design values from that frame to the device the app is running on,
/// so a screen built from the design looks right on an iPhone SE, a Pro Max or an iPad.
///
/// Set it up once at the root of the app:
///
/// ```swift
/// WindowGroup {
///     RootView()
///         .koshResponsive()
/// }
/// ```
///
/// Then read it in any screen:
///
/// ```swift
/// @Environment(\.koshScreen) private var screen
///
/// Text("₹1,24,500")
///     .font(.system(size: screen.font(34), weight: .bold))
///     .padding(.horizontal, screen.horizontalPadding)
///     .frame(height: screen.h(180))
/// ```
public struct KoshScreen: Equatable, Sendable {

    /// The frame the Stitch designs use.
    public static let designWidth: CGFloat = 390
    public static let designHeight: CGFloat = 844

    /// Size of the area the app is drawn in, in points.
    public let size: CGSize

    public init(size: CGSize) {
        self.size = size
    }

    public var width: CGFloat { size.width }
    public var height: CGFloat { size.height }

    // MARK: - Device class

    public enum SizeClass: Sendable {
        /// iPhone SE, iPhone mini (width < 375).
        case compact
        /// Standard and Pro iPhones (375 ..< 428).
        case regular
        /// Plus / Pro Max iPhones (428 ..< 600).
        case large
        /// iPad and wider windows (≥ 600).
        case tablet
    }

    public var sizeClass: SizeClass {
        switch width {
        case ..<375: .compact
        case ..<428: .regular
        case ..<600: .large
        default: .tablet
        }
    }

    public var isCompact: Bool { sizeClass == .compact }
    public var isTablet: Bool { sizeClass == .tablet }
    /// True for short phones (iPhone SE height), where vertical space is tight.
    public var isShort: Bool { height < 700 }

    // MARK: - Scale factors

    /// Width scale, capped so content does not blow up on iPad.
    public var widthScale: CGFloat {
        clamp(contentWidth / Self.designWidth, min: 0.82, max: 1.15)
    }

    /// Height scale, capped to a sensible range.
    public var heightScale: CGFloat {
        clamp(height / Self.designHeight, min: 0.8, max: 1.2)
    }

    /// Gentle scale for text: moves half as much as the width scale,
    /// so text never gets too small or too large. Dynamic Type applies on top.
    public var fontScale: CGFloat {
        1 + (widthScale - 1) * 0.5
    }

    // MARK: - Scaling helpers

    /// Scales a horizontal design value (widths, horizontal padding, corner radius).
    public func w(_ value: CGFloat) -> CGFloat { (value * widthScale).rounded() }

    /// Scales a vertical design value (heights, vertical spacing).
    public func h(_ value: CGFloat) -> CGFloat { (value * heightScale).rounded() }

    /// Scales a font size from the design.
    public func font(_ size: CGFloat) -> CGFloat { (size * fontScale).rounded() }

    /// Scales a square value (icons, avatars) by the smaller of the two scales,
    /// so square items stay square and fit on short screens.
    public func square(_ value: CGFloat) -> CGFloat {
        (value * min(widthScale, heightScale)).rounded()
    }

    /// Fraction of the screen width, e.g. `screen.percentWidth(0.5)`.
    public func percentWidth(_ fraction: CGFloat) -> CGFloat { width * fraction }

    /// Fraction of the screen height, e.g. `screen.percentHeight(0.3)`.
    public func percentHeight(_ fraction: CGFloat) -> CGFloat { height * fraction }

    /// Picks a value per device class.
    public func value<T>(compact: T, regular: T, large: T? = nil, tablet: T? = nil) -> T {
        switch sizeClass {
        case .compact: compact
        case .regular: regular
        case .large: large ?? regular
        case .tablet: tablet ?? large ?? regular
        }
    }

    // MARK: - Layout

    /// Widest the main content column should get. Keeps phone layouts
    /// readable on iPad instead of stretching cards edge to edge.
    public static let maxContentWidth: CGFloat = 560

    /// Width of the main content column.
    public var contentWidth: CGFloat { min(width, Self.maxContentWidth) }

    /// Side margin for screen content (20 pt in the design).
    public var horizontalPadding: CGFloat {
        value(compact: 16, regular: 20, large: 24, tablet: 32)
    }

    /// Number of columns for grids such as quick actions.
    public var gridColumns: Int {
        value(compact: 3, regular: 4, tablet: 6)
    }

    private func clamp(_ x: CGFloat, min lo: CGFloat, max hi: CGFloat) -> CGFloat {
        Swift.min(Swift.max(x, lo), hi)
    }
}

// MARK: - Environment

private struct KoshScreenKey: EnvironmentKey {
    static let defaultValue = KoshScreen(
        size: CGSize(width: KoshScreen.designWidth, height: KoshScreen.designHeight)
    )
}

public extension EnvironmentValues {
    /// Responsive sizing for the current screen. Set by `.koshResponsive()`.
    var koshScreen: KoshScreen {
        get { self[KoshScreenKey.self] }
        set { self[KoshScreenKey.self] = newValue }
    }
}

// MARK: - View modifiers

private struct KoshResponsiveModifier: ViewModifier {
    @State private var size = CGSize(width: KoshScreen.designWidth, height: KoshScreen.designHeight)

    func body(content: Content) -> some View {
        content
            .environment(\.koshScreen, KoshScreen(size: size))
            .onGeometryChange(for: CGSize.self) { proxy in
                proxy.size
            } action: { newSize in
                size = newSize
            }
    }
}

public extension View {
    /// Measures the screen and gives every child view a `KoshScreen`.
    /// Apply once, at the root of the app (and on each sheet's root if needed).
    func koshResponsive() -> some View {
        modifier(KoshResponsiveModifier())
    }

    /// Centres content in a column no wider than `KoshScreen.maxContentWidth`,
    /// with the standard side margin. Use on each screen's main content.
    func koshContentColumn() -> some View {
        modifier(KoshContentColumnModifier())
    }
}

private struct KoshContentColumnModifier: ViewModifier {
    @Environment(\.koshScreen) private var screen

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, screen.horizontalPadding)
            .frame(maxWidth: KoshScreen.maxContentWidth)
            .frame(maxWidth: .infinity)
    }
}
