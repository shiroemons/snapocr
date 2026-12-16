import SwiftUI

extension EnvironmentValues {
    @Entry var controlMaterial: ControlMaterial = .standard
}

enum ControlMaterial {
    case standard
    case glass
    case opaque

    init(glassEnabled: Bool, reduceTransparency: Bool, contrast: ColorSchemeContrast) {
        if reduceTransparency || contrast == .increased {
            self = .opaque
        } else {
            self = glassEnabled ? .glass : .standard
        }
    }

    @ViewBuilder var barBackground: some View {
        switch self {
        case .standard:
            Rectangle().fill(.bar)
        case .glass:
            Color.clear
        case .opaque:
            Color(nsColor: .windowBackgroundColor)
        }
    }
}

struct HistoryBarStyle: ViewModifier {
    @Environment(\.controlMaterial) private var material
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        // 検索欄のフォーカスを保つため、バー自体は条件分岐で作り直さない。
        content
            .background { material.barBackground }
            .glassEffect(material == .glass ? .regular : .identity, in: .rect(cornerRadius: 16))
            .background(
                Color.black.opacity(material == .glass && scheme == .dark ? 0.45 : 0),
                in: .rect(cornerRadius: 16)
            )
            .padding(material == .glass ? 8 : 0)
    }
}
