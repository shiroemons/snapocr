# SnapOCR

<p align="center">
  <strong>macOS menu bar OCR utility — capture any text on screen with a hotkey</strong>
</p>

<p align="center">
  <a href="https://github.com/shiroemons/snapocr/releases/latest"><img src="https://img.shields.io/github/v/release/shiroemons/snapocr?style=flat-square" alt="Latest Release"></a>
  <a href="https://github.com/shiroemons/snapocr/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/shiroemons/snapocr/ci.yml?branch=main&amp;style=flat-square" alt="CI on main"></a>
  <a href="https://github.com/shiroemons/snapocr/blob/main/LICENSE"><img src="https://img.shields.io/github/license/shiroemons/snapocr?style=flat-square" alt="MIT License"></a>
  <img src="https://img.shields.io/badge/platform-macOS%2026%2B-blue?style=flat-square" alt="macOS 26+">
  <img src="https://img.shields.io/badge/swift-6-orange?style=flat-square" alt="Swift 6">
</p>

SnapOCR copies text from images, videos and other places where you can't select it. Press `⌃⇧O`, drag over the text and paste with `⌘V`.

## Features

- **On-device OCR** — Apple VisionKit recognizes text, including vertical Japanese (縦書き). SnapOCR processes images in memory and never saves them to disk.
- **Language settings** — Choose from 30 recognition options in **Settings → OCR**. Japanese and English are enabled by default. The app interface is available in both languages.
- **Encrypted history** — Re-copy any of the five most recent captures from the menu bar, or search and delete entries in **Show All History**.
- **Optional privacy controls** — Require authentication to view history, bind the encryption key to this Mac or clear copied text after 60 seconds.
- **Signed updates** — Check for updates from the menu bar or configure automatic updates in **Settings → Updates**.

## Requirements

- macOS 26.0 (Tahoe) or later
- Apple silicon (arm64)

## Upgrading to 1.2.0

**Back up your [history store and macOS Keychain](PRIVACY.md#data-storage) together before upgrading.** SnapOCR encrypts existing history from 1.1.x the first time it successfully opens the store. Older versions cannot read the encrypted entries. History from [1.0.0 and earlier](PRIVACY.md#versions-100-and-earlier) is not imported automatically.

To update an existing installation, choose **Check for Updates** in the SnapOCR menu.

## Install

### Homebrew (recommended)

```bash
brew tap shiroemons/tap
brew install --cask snapocr
```

### Manual

Download the latest `.dmg` from [Releases](https://github.com/shiroemons/snapocr/releases/latest), open it, and drag SnapOCR to your Applications folder.

## Usage

1. Launch SnapOCR — it appears in your menu bar
2. Grant **Screen Recording** permission when prompted (required for screen capture)
3. Press `⌃⇧O` (Ctrl + Shift + O) to start capturing
4. Drag to select a region containing text
5. The recognized text is copied to your clipboard — just `⌘V` to paste

Press Escape to cancel selection. In Settings you can change the shortcut, recognition languages, notifications and history limit.

Settings remembers the last pane you opened. Use the toolbar to switch panes. The window title shows the current selection.

**Settings → General → Use Liquid Glass** controls the appearance of all SnapOCR views. Settings, OCR History and setup share a translucent background that extends behind the title bar. The menu's capture button, setup's primary buttons and the history search and selection bars use Liquid Glass. Settings forms keep their standard macOS controls.

macOS draws the menu background and rounded corners in both modes. The switch changes the capture button and the background of toasts. During region selection, only the cursor's coordinate and size labels get a translucent backing. The selected area stays clear. macOS and Sparkle manage their own dialogs and windows.

Liquid Glass is on by default. Changes take effect immediately and persist across launches. Turn it off to hide content behind SnapOCR windows. With **Reduce Transparency** or **Increase Contrast** enabled in macOS, SnapOCR uses opaque backgrounds while keeping your preference.

## History and privacy

By default, SnapOCR saves the last 100 results and encrypts the text with a key stored in the macOS Keychain. Timestamps and language codes remain readable. To stop saving new results, turn off **Settings → History → Save OCR History** and choose whether to keep or delete existing entries.

The following protections are optional.

- **General → Clear copied text after 60 seconds** clears the last OCR result or copy from history if SnapOCR is still running and the clipboard hasn't changed. It cannot erase copies held by other apps or devices.
- **History → Require authentication to view history** hides recent captures and asks for macOS authentication before opening the list. Closing the window locks it again.
- **History → Rotate Key…** re-encrypts the entire history after authentication. Choose **Keychain** for a transferable key or **This Mac only (Secure Enclave)** to bind it to the current Mac. Before moving to another Mac, rotate back to **Keychain** on the original Mac and make a new backup. A device-bound backup cannot be restored on a different Mac.

The history lock doesn't hide text in notifications or on-screen messages. Notification previews and **Screen Toast** are both off by default. See the [privacy policy](PRIVACY.md) for details about the clipboard, backups and network access.

## Tech Stack

| Component | Technology |
|-----------|-----------|
| Language | Swift 6 (language mode 6.0, Swift 6.4 toolchain in Xcode 27) |
| Architecture | MVVM + Service layer |
| UI | SwiftUI + NSMenu/NSHostingView hybrid (deployment target macOS 26.0) |
| OCR | Apple VisionKit (ImageAnalyzer) |
| Screen Capture | ScreenCaptureKit |
| Global Hotkey | Carbon API (RegisterEventHotKey) |
| History | SwiftData, CryptoKit (AES-256-GCM), Keychain and optional Secure Enclave protection |
| Auto-Update | Sparkle 2.11.0 (Swift Package Manager) |
| Linters | SwiftLint, actionlint and ShellCheck |
| Testing | Swift Testing and XCTest performance metrics |
| CI/CD | GitHub Actions |

## Development

### Prerequisites

- Xcode 27.1+
- `jq` for the line coverage check

`xcodebuild` and `swiftlint` do not work while `xcode-select` points to the Command Line Tools. Check with `xcode-select -p`, and if needed set `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` for the command or switch with `sudo xcode-select -s`.

### Build

```bash
git clone https://github.com/shiroemons/snapocr.git
cd snapocr
open SnapOCR.xcodeproj
```

Build and run with `⌘R` in Xcode. Debug builds use the name **SnapOCR Dev** and a separate bundle identifier. Automatic update checks are disabled in Debug.

### Test

```bash
results="$(mktemp -d)/TestResults.xcresult"
xcodebuild test -scheme SnapOCR -destination 'platform=macOS' \
  -disableAutomaticPackageResolution -enableCodeCoverage YES \
  -parallel-testing-enabled YES \
  -resultBundlePath "$results" CODE_SIGNING_ALLOWED=NO
xcrun xcresulttool get test-results summary --path "$results"
xcrun xccov view --report --only-targets "$results"
bash scripts/check-coverage.sh "$results"
```

CI requires every executable line of `SnapOCR.app` to run. The coverage check uses `jq` to compare exact line counts from `xccov` and lists files with missed lines. The tests run VisionKit on generated text, migrate a temporary SQLite store and simulate selection events. The ScreenCaptureKit test captures only its own temporary window and requires a graphical session. Capturing other apps and installing signed updates require separate validation.

CI runs the full test suite and coverage check on macOS 26 with Xcode 26.6. The macOS 27 virtual runner lacks the Neural Engine required by its text recognition model. A separate job uses Xcode 27.1 for Debug and Release builds, lint and type-aware analysis.

To inspect the time and memory measurements for opening and searching 500 encrypted in-memory records, run `xcrun xcresulttool get test-results metrics --path "$results"`.

### Lint

Debug and Release builds treat Swift warnings as errors. CI runs SwiftLint on app and test sources, including type-aware checks using the full Debug build log. It also checks workflow definitions and shell scripts.

```bash
brew install swiftlint actionlint shellcheck
swiftlint --strict
actionlint
shellcheck build.sh scripts/*.sh

# Use a fresh build directory so the compiler log covers every source file.
work=$(mktemp -d)
xcodebuild build-for-testing -scheme SnapOCR -destination 'platform=macOS' \
  -disableAutomaticPackageResolution -derivedDataPath "$work/build" \
  CODE_SIGNING_ALLOWED=NO > "$work/compiler.log" && \
  bash scripts/analyze.sh "$work/compiler.log"
```

## Documentation

- [Requirements (要求定義書)](docs/requirements.md)
- [Verification matrix (動作確認マトリクス)](docs/verification.md)
- [Privacy Policy](PRIVACY.md)

## Contributing

Contributions are welcome! Please feel free to submit a Pull Request.

1. Fork the repository
2. Create your feature branch (`git checkout -b feature/amazing-feature`)
3. Commit your changes (`git commit -m 'Add amazing feature'`)
4. Push to the branch (`git push origin feature/amazing-feature`)
5. Open a Pull Request

## License

This project is licensed under the MIT License — see the [LICENSE](LICENSE) file for details.

## Acknowledgments

- [Sparkle](https://sparkle-project.org/) — Software update framework for macOS
- [SwiftLint](https://github.com/realm/SwiftLint) — Swift style and conventions enforcer
- Apple VisionKit — On-device OCR engine
