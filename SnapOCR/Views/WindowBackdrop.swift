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

// Settings と NSHostingView で同じ見た目にするため、タイトルバーの背景だけを透過する。
// タイトルの描画は AppKit に任せ、本文はセーフエリア内に残す。
private struct TitleBarBackground: NSViewRepresentable {
    let sharesBackground: Bool
    let isSettingsWindow: Bool

    func makeNSView(context _: Context) -> WindowObserver {
        let observer = WindowObserver()
        observer.isSettingsWindow = isSettingsWindow
        return observer
    }

    func updateNSView(_ view: WindowObserver, context _: Context) {
        if view.sharesBackground != sharesBackground {
            view.sharesBackground = sharesBackground
        }
    }

    final class WindowObserver: NSView {
        var isSettingsWindow = false
        var sharesBackground = false {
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

struct WindowBackground: View {
    let material: ControlMaterial
    var isSettingsWindow = false
    @Environment(\.colorScheme) private var scheme

    // 設定ではガラスをオフにしても淡い背景を上端までつなぐ。アクセシビリティの不透明表示は優先する。
    private var sharesBackground: Bool {
        material == .glass || (isSettingsWindow && material == .standard)
    }

    var body: some View {
        Color(nsColor: .windowBackgroundColor)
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
                    .opacity(scheme == .dark ? 0.24 : 0.36)
                    .overlay {
                        LinearGradient(
                            // ガラスのタブが明るくなるため、背面は文字と逆の明度に寄せる。
                            colors: [scheme == .dark ? .black.opacity(0.25) : .white.opacity(0.32), .clear],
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
                TitleBarBackground(sharesBackground: sharesBackground, isSettingsWindow: isSettingsWindow)
            }
    }
}
