import SwiftUI

/// Kosh colours, taken from the Stitch project "Kosh - Agentic Banking Demo"
/// and docs/DESIGN.md. Light mode only for now.
public enum KoshColor {

    // MARK: - Brand

    public static let deepIndigo = Color(hex: 0x1E1B4B)
    public static let royalBlue = Color(hex: 0x3730A3)
    public static let teal = Color(hex: 0x0D9488)

    /// Brand gradient, top-left → bottom-right.
    /// Use only on the main balance card, primary buttons and the lock screen.
    public static let brandGradient = LinearGradient(
        colors: [deepIndigo, royalBlue, teal],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    // MARK: - Primary / secondary

    public static let primary = Color(hex: 0x3730A3)
    public static let onPrimary = Color(hex: 0xFFFFFF)
    public static let primaryContainer = Color(hex: 0xE2DFFF)
    public static let onPrimaryContainer = Color(hex: 0x0F0069)

    public static let secondary = Color(hex: 0x006A61)
    public static let onSecondary = Color(hex: 0xFFFFFF)
    public static let secondaryContainer = Color(hex: 0xB3FFF3)
    public static let onSecondaryContainer = Color(hex: 0x00201D)

    // MARK: - Base

    /// Screen background.
    public static let background = Color(hex: 0xF8FAFC)
    public static let surface = Color(hex: 0xFFFFFF)
    public static let onSurface = Color(hex: 0x0F172A)
    /// Cards and lists.
    public static let card = Color(hex: 0xFFFFFF)
    /// Titles, amounts.
    public static let textPrimary = Color(hex: 0x0F172A)
    /// Labels, dates, hints.
    public static let textSecondary = Color(hex: 0x64748B)
    /// Lines between rows.
    public static let divider = Color(hex: 0xE2E8F0)

    // MARK: - Meaning

    /// Credits (+₹) and success states.
    public static let success = Color(hex: 0x16A34A)
    public static let onSuccess = Color(hex: 0x272727)
    public static let successContainer = Color(hex: 0xDCFCE7)
    public static let onSuccessContainer = Color(hex: 0x14532D)

    /// Debits. Deliberately not red.
    public static let moneyOut = Color(hex: 0x0F172A)

    /// Errors, sign out, destructive actions.
    public static let error = Color(hex: 0xDC2626)
    public static let onError = Color(hex: 0xFFFFFF)
    public static let errorContainer = Color(hex: 0xFEE2E2)
    public static let onErrorContainer = Color(hex: 0x7F1D1D)

    /// Limits, cooling-off notices.
    public static let warning = Color(hex: 0xD97706)
    public static let onWarning = Color(hex: 0x0F172A)
    public static let warningContainer = Color(hex: 0xFEF3C7)
    public static let onWarningContainer = Color(hex: 0x78350F)

    /// Assistant, insights, sparkle icon.
    public static let aiAccent = Color(hex: 0x8B5CF6)
    public static let onAIAccent = Color(hex: 0x0A0F1C)
    public static let aiAccentContainer = Color(hex: 0xF6EDFF)
    public static let onAIAccentContainer = Color(hex: 0x23005C)
}

public extension Color {
    /// Creates a colour from a 0xRRGGBB value.
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}
