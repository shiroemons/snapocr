import AppKit
import SwiftUI

struct WindowBackdrop: ViewModifier {
    let settings: SettingsService
    var isSettingsWindow = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let material = ControlMaterial(
            glassEnabled: settings.isLiquidGlassEnabled,
            reduceTransparency: reduceTransparency,
            contrast: contrast
        )
        content
            .environment(\.controlMaterial, material)
            .background { WindowBackground(material: material, isSettingsWindow: isSettingsWindow) }
    }
}

// 本文はセーフエリア内に保ち、背景だけをタイトルバーの下まで広げる。
private struct WindowAppearance: NSViewRepresentable {
    let material: ControlMaterial
    let isSettingsWindow: Bool

    func makeNSView(context _: Context) -> WindowObserver {
        let observer = WindowObserver()
        observer.isSettingsWindow = isSettingsWindow
        return observer
    }

    func updateNSView(_ view: WindowObserver, context _: Context) {
        if view.material != material {
            view.material = material
        }
    }

    final class WindowObserver: NSView {
        var isSettingsWindow = false
        var material = ControlMaterial.standard {
            didSet { scheduleUpdate() }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            scheduleUpdate()
        }

        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            scheduleUpdate()
        }

        private func scheduleUpdate() {
            // レイアウト中の styleMask 変更による AppKit の再入を避ける。
            Task { @MainActor [weak self] in self?.applyAppearance() }
        }

        private func applyAppearance() {
            guard let window else { return }
            if !window.styleMask.contains(.fullSizeContentView) {
                // 変更前の本文領域がタイトルバーの高さだけ縮まないようにする。
                let frame = window.frame
                window.styleMask.insert(.fullSizeContentView)
                window.setFrame(frame, display: false)
            }
            // 背景だけを透過し、オフやアクセシビリティ設定の変更時には標準の下地に戻す。
            let glass = material == .glass
            window.isOpaque = !glass
            window.backgroundColor = glass ? .clear : .windowBackgroundColor
            let sharesBackground = glass || (isSettingsWindow && material == .standard)
            window.titlebarAppearsTransparent = sharesBackground
            window.titlebarSeparatorStyle = sharesBackground ? .none : .automatic
            // タイトルバーの再構成で固定サイズの設定画面に拡大ボタンが復活するのを防ぐ。
            if isSettingsWindow {
                window.standardWindowButton(.zoomButton)?.isEnabled = false
                window.standardWindowButton(.miniaturizeButton)?.isEnabled = false
            }
        }
    }
}

private struct DesktopBackdrop: NSViewRepresentable {
    func makeNSView(context _: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .behindWindow
        view.material = .underWindowBackground
        view.alphaValue = 0.50
        return view
    }

    func updateNSView(_: NSVisualEffectView, context _: Context) {}
}

struct WindowBackground: View {
    let material: ControlMaterial
    var isSettingsWindow = false
    @Environment(\.colorScheme) private var scheme

    private var backgroundTint: Color {
        guard material == .glass else { return Color(nsColor: .windowBackgroundColor) }
        // 暗い外観で背後が白くても、履歴の日時や一括操作の文字が埋もれないようにする。
        return scheme == .dark ? .black.opacity(0.65) : .white.opacity(0.50)
    }

    var body: some View {
        backgroundTint
            .background {
                if material == .glass {
                    DesktopBackdrop().allowsHitTesting(false)
                }
            }
            .overlay {
                switch material {
                case .glass:
                    MeshGradient(
                        width: 3, height: 3,
                        points: [
                            [0, 0], [0.63, 0], [1, 0],
                            [0, 0.64], [0.4, 0.42], [1, 0.36],
                            [0, 1], [0.52, 1], [1, 1]
                        ],
                        colors: [
                            .indigo, .blue.opacity(0.28), .cyan.opacity(0.85),
                            .blue.opacity(0.55), .clear, .teal.opacity(0.45),
                            .indigo.opacity(0.8), .blue.opacity(0.32), .teal.opacity(0.8)
                        ]
                    )
                    .opacity(scheme == .dark ? 0.10 : 0.16)
                    .overlay {
                        LinearGradient(
                            // ガラスのタブが明るくなるため、背面は文字と逆の明度に寄せる。
                            colors: [scheme == .dark ? .black.opacity(0.36) : .white.opacity(0.32), .clear],
                            startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.28)
                        )
                    }
                case .standard:
                    LinearGradient(
                        colors: [Color.accentColor.opacity(0.10), .clear, Color.success.opacity(0.05)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                case .opaque:
                    Color.clear
                }
            }
            .ignoresSafeArea(.container, edges: .top)
            .background {
                WindowAppearance(material: material, isSettingsWindow: isSettingsWindow)
            }
    }
}
