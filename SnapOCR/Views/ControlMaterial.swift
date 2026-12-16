import SwiftUI

extension EnvironmentValues {
    @Entry var controlMaterial: ControlMaterial = .standard
}

struct MaterialPreferences: DynamicProperty {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func resolve(_ settings: SettingsService) -> ControlMaterial {
        ControlMaterial(
            glassEnabled: settings.isLiquidGlassEnabled,
            reduceTransparency: reduceTransparency,
            contrast: contrast
        )
    }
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

struct PrimaryActionStyle: ViewModifier {
    @Environment(\.controlMaterial) private var material

    func body(content: Content) -> some View {
        if material == .glass {
            content.buttonStyle(.glassProminent).tint(.selectionFill)
        } else {
            content.buttonStyle(.borderedProminent)
        }
    }
}

// メニューや通知の外枠はホストに任せ、アプリが描く領域内だけで明暗を整える。
struct PanelBackground: View {
    let material: ControlMaterial
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let base = Color(nsColor: .windowBackgroundColor)
        if material == .glass {
            LinearGradient(
                colors: [.indigo.opacity(0.16), .clear, .teal.opacity(0.14)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            .background(scheme == .dark ? Color.black.opacity(0.78) : Color.white.opacity(0.78))
        } else {
            base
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
