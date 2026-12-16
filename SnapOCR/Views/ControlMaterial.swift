import SwiftUI

enum ControlMaterial {
    case standard
    case glass
    case opaque

    init(glassEnabled: Bool, reduceTransparency: Bool) {
        if reduceTransparency {
            self = .opaque
        } else {
            self = glassEnabled ? .glass : .standard
        }
    }

    @ViewBuilder
    func settingsAction(_ content: some View) -> some View {
        if self == .glass {
            content.buttonStyle(.glass)
        } else {
            content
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

struct SettingsActionStyle: ViewModifier {
    let settings: SettingsService
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let material = ControlMaterial(
            glassEnabled: settings.isLiquidGlassEnabled, reduceTransparency: reduceTransparency
        )
        material.settingsAction(content)
    }
}

struct HistoryBarStyle: ViewModifier {
    let settings: SettingsService
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let material = ControlMaterial(
            glassEnabled: settings.isLiquidGlassEnabled, reduceTransparency: reduceTransparency
        )
        // 検索欄のフォーカスを保つため、バー自体は条件分岐で作り直さない。
        content
            .background { material.barBackground }
            .glassEffect(material == .glass ? .regular : .identity, in: .rect(cornerRadius: 16))
            .padding(material == .glass ? 8 : 0)
    }
}
