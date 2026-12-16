import SwiftUI

struct WindowBackdrop: View {
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        LinearGradient(
            colors: [Color.accentColor.opacity(0.10), .clear, Color.success.opacity(0.05)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .opacity(contrast == .increased ? 0 : 1)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}
