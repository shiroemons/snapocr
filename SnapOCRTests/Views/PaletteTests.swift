import AppKit
import Testing

@MainActor
struct PaletteTests {
    @Test(arguments: [
        (NSAppearance.Name.aqua, 4.5),
        (.darkAqua, 4.5),
        (.accessibilityHighContrastAqua, 7.0),
        (.accessibilityHighContrastDarkAqua, 7.0)
    ])
    func controlsContrastWithTheirBackgrounds(name: NSAppearance.Name, minimum: Double) throws {
        let appearance = try #require(NSAppearance(named: name))
        let background = try luminance(of: .windowBackgroundColor, in: appearance)
        // 小さな補足文は色のついた背景でも読めるよう、単色の背景では余裕を持たせる。
        for (asset, target) in [("AccentColor", minimum), ("Success", minimum), ("SupportingText", 7.0)] {
            let color = try #require(NSColor(named: asset, bundle: .main))
            let foreground = try luminance(of: color, in: appearance)
            let ratio = (max(foreground, background) + 0.05) / (min(foreground, background) + 0.05)
            #expect(ratio >= target, "\(asset) / \(name.rawValue)")
        }
        let fill = try #require(NSColor(named: "SelectionFill", bundle: .main))
        let selection = try luminance(of: fill, in: appearance)
        #expect(1.05 / (selection + 0.05) >= minimum, "SelectionFill / \(name.rawValue)")
    }

    private func luminance(of color: NSColor, in appearance: NSAppearance) throws -> Double {
        var resolved: NSColor?
        appearance.performAsCurrentDrawingAppearance {
            resolved = color.usingColorSpace(.sRGB)
        }
        let rgb = try #require(resolved)
        #expect(rgb.alphaComponent == 1)
        return 0.2126 * linear(rgb.redComponent)
            + 0.7152 * linear(rgb.greenComponent)
            + 0.0722 * linear(rgb.blueComponent)
    }

    private func linear(_ channel: Double) -> Double {
        channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
    }
}
