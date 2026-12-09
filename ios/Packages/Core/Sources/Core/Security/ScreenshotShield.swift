import SwiftUI
import UIKit

/// Keeps the app out of screenshots and screen recordings.
///
/// iOS has no API that stops a user from taking a screenshot. What it does
/// have is secure text entry: a password field's text is drawn in a layer the
/// system leaves out of every capture. `ScreenshotShield` moves the whole
/// window's layer inside that secure layer, so the app still works normally
/// on screen, but a screenshot, a screen recording or AirPlay mirroring shows
/// a black window.
///
/// Because it works on the window, it also covers sheets, full-screen covers
/// and dialogs, which SwiftUI presents outside the root view.
///
/// Turn it on once, at the root of the app:
///
/// ```swift
/// RootView()
///     .screenshotProtected()
/// ```
@MainActor
public enum ScreenshotShield {

    /// Hides `window` from screenshots and recordings. Safe to call more than once.
    public static func protect(_ window: UIWindow) {
        guard !isProtected(window) else { return }

        let field = ShieldField()
        field.isSecureTextEntry = true
        field.isUserInteractionEnabled = false
        field.isAccessibilityElement = false
        field.accessibilityElementsHidden = true
        // The window's layer ends up drawn in the field's coordinates, so the
        // field must sit exactly over the window, origin at (0, 0).
        field.frame = window.bounds
        field.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        window.addSubview(field)
        field.layoutIfNeeded()

        // Without a parent layer, or without the secure layer, moving the
        // window's layer would loop it into itself. Leave the window as it is.
        guard let parent = window.layer.superlayer,
              let secureLayer = secureLayer(in: field)
        else {
            field.removeFromSuperview()
            return
        }

        // The field's layer goes up beside the window's, and the window's
        // layer goes inside the field's secure layer. Views and touches are
        // unchanged: only what gets drawn into captures is.
        parent.addSublayer(field.layer)
        secureLayer.frame = field.layer.bounds
        secureLayer.addSublayer(window.layer)
    }

    /// True once `protect(_:)` has run on `window`.
    public static func isProtected(_ window: UIWindow) -> Bool {
        window.subviews.contains { $0 is ShieldField }
    }

    /// The layer secure text entry hides from captures: the field's text canvas.
    private static func secureLayer(in field: UITextField) -> CALayer? {
        let canvas = field.subviews.first {
            NSStringFromClass(type(of: $0)).contains("CanvasView")
        }
        return (canvas ?? field.subviews.first)?.layer
    }
}

/// The password field that carries the secure layer. A type of its own, so
/// `isProtected` can find it.
private final class ShieldField: UITextField {}

// MARK: - SwiftUI

public extension View {
    /// Shows the app as a black window in screenshots and screen recordings.
    /// Apply once, at the root of the app. Pass `false` to leave captures alone,
    /// e.g. for UI tests that attach screenshots.
    func screenshotProtected(_ isEnabled: Bool = true) -> some View {
        background {
            if isEnabled {
                WindowShieldInstaller()
                    .frame(width: 0, height: 0)
                    .accessibilityHidden(true)
            }
        }
    }
}

/// Finds the window the view lands in and shields it.
private struct WindowShieldInstaller: UIViewRepresentable {
    func makeUIView(context: Context) -> InstallerView { InstallerView() }
    func updateUIView(_ uiView: InstallerView, context: Context) {}

    final class InstallerView: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard let window else { return }
            // Wait a run loop turn so the window is attached to its scene
            // and its layer has a parent.
            DispatchQueue.main.async { [weak window] in
                guard let window else { return }
                ScreenshotShield.protect(window)
            }
        }
    }
}
