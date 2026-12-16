//
//  CaptureActionView.swift
//  SnapOCR
//

import SwiftUI

@MainActor
struct CaptureActionView: View {
    @Environment(\.controlMaterial) private var material
    let settingsService: SettingsService
    let hotkeyLabel: String
    let isPermissionGranted: Bool
    let onCapture: () -> Void

    private var bundle: Bundle { settingsService.localizationBundle }

    var body: some View {
        VStack(spacing: 8) {
            Button(action: onCapture) {
                HStack(spacing: 8) {
                    Image(systemName: "camera.viewfinder")
                        .font(.body)
                        .accessibilityHidden(true)
                    Text(String(localized: "Capture Text", bundle: bundle, comment: "Main capture button label"))
                        .font(.body)
                        .fontWeight(.medium)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
                .frame(minHeight: material == .glass ? 36 : nil)
                .contentShape(.capsule)
            }
            .modifier(CaptureButtonStyle())
            .controlSize(.large)
            .disabled(!isPermissionGranted)
            .accessibilityHint(
                isPermissionGranted
                    ? String(
                        localized: "Starts text capture",
                        bundle: bundle,
                        comment: "Accessibility hint for capture button when enabled"
                    )
                    : String(
                        localized: "Screen recording permission required",
                        bundle: bundle,
                        comment: "Accessibility hint for capture button when disabled"
                    )
            )

            Text(String(
                localized: "Hotkey: \(hotkeyLabel)",
                bundle: bundle,
                comment: "Hotkey label shown below capture button"
            ))
                .font(.caption2)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }
}

private struct CaptureButtonStyle: ViewModifier {
    @Environment(\.controlMaterial) private var material
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        if material == .glass {
            // キーウィンドウにならないメニューでも有効なラベルが淡くならないよう、背景にだけガラスを適用する。
            let glass = scheme == .dark ? Glass.regular.tint(.black.opacity(0.2)) : .regular
            content.buttonStyle(.plain)
                .glassEffect(glass.interactive(), in: .capsule)
        } else {
            content.buttonStyle(.borderedProminent).tint(.selectionFill).foregroundStyle(.white)
        }
    }
}

#if DEBUG
#Preview {
    VStack {
        CaptureActionView(settingsService: SettingsService(), hotkeyLabel: "⌃⇧O", isPermissionGranted: true) {
            // capture
        }
        Divider()
        CaptureActionView(settingsService: SettingsService(), hotkeyLabel: "⌃⇧O", isPermissionGranted: false) {
            // capture
        }
    }
    .frame(width: 320)
    .padding()
}
#endif
