import SwiftUI

/// 56 pt round icon with a label underneath: Send, Request, Scan QR…
public struct QuickActionButton: View {
    @Environment(\.koshScreen) private var screen

    private let title: String
    private let systemImage: String
    private let action: () -> Void

    public init(_ title: String, systemImage: String, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            VStack(spacing: screen.h(KoshSpacing.xs)) {
                Image(systemName: systemImage)
                    .font(.system(size: screen.font(22)))
                    .foregroundStyle(KoshColor.primary)
                    .frame(width: screen.square(56), height: screen.square(56))
                    .background(KoshColor.primaryContainer, in: Circle())
                Text(title)
                    .font(KoshFont.caption(screen).weight(.medium))
                    .foregroundStyle(KoshColor.textPrimary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    HStack {
        QuickActionButton("Send", systemImage: "arrow.up.right") {}
        QuickActionButton("Request", systemImage: "arrow.down.left") {}
        QuickActionButton("Scan QR", systemImage: "qrcode.viewfinder") {}
    }
    .padding()
}
