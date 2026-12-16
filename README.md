# SnapOCR

<p align="center">
  <strong>macOS menu bar OCR utility — capture any text on screen with a hotkey</strong>
</p>

<p align="center">
  <a href="https://github.com/shiroemons/snapocr/releases/latest"><img src="https://img.shields.io/github/v/release/shiroemons/snapocr?style=flat-square" alt="Latest Release"></a>
  <a href="https://github.com/shiroemons/snapocr/blob/main/LICENSE"><img src="https://img.shields.io/github/license/shiroemons/snapocr?style=flat-square" alt="MIT License"></a>
  <img src="https://img.shields.io/badge/platform-macOS%2026%2B-blue?style=flat-square" alt="macOS 26+">
  <img src="https://img.shields.io/badge/swift-6-orange?style=flat-square" alt="Swift 6">
</p>

SnapOCR is a lightweight macOS menu bar app that captures any text on your screen and copies it to your clipboard. Press a global hotkey, select a region, and the recognized text is instantly ready to paste.

## Features

- **Global Hotkey** — Press `⌃⇧O` from anywhere to start capturing
- **Rectangle Selection** — Select any region on screen, just like a screenshot
- **Instant OCR** — Powered by Apple VisionKit (ImageAnalyzer), runs entirely on-device
- **Vertical Text Support** — Handles Japanese vertical writing (縦書き) natively
- **Clipboard Copy** — Recognized text is copied to clipboard automatically
- **Capture History** — Search, re-copy and delete OCR results. History is on by default and keeps the latest 100 entries
- **No Image Saved** — Captured images are processed in memory only, never written to disk
- **Privacy** — OCR runs on-device. Network access is used for update checks and downloads
- **Bilingual UI** — Japanese and English

## Install

### Homebrew (recommended)

```bash
brew tap shiroemons/tap
brew install --cask snapocr
```

### Manual

Download the latest `.dmg` from [Releases](https://github.com/shiroemons/snapocr/releases/latest), open it, and drag SnapOCR to your Applications folder.

## Requirements

- macOS 26.0 (Tahoe) or later
- Apple Silicon (arm64)

## Usage

1. Launch SnapOCR — it appears in your menu bar
2. Grant **Screen Recording** permission when prompted (required for screen capture)
3. Press `⌃⇧O` (Ctrl + Shift + O) to start capturing
4. Drag to select a region containing text
5. The recognized text is copied to your clipboard — just `⌘V` to paste

Press Escape to cancel selection. In Settings you can change the shortcut, recognition languages, notifications and history limit.

SnapOCR encrypts saved OCR text with a key in the macOS Keychain. Existing sandbox history is migrated on first successful open. Back up the store and Keychain together before upgrading. Older versions cannot read encrypted entries. For sensitive text, turn off **Save OCR History** and choose whether to delete existing records. Notification previews are off by default. Screen Toast is a separate option that displays recognized text when enabled. See the [privacy policy](PRIVACY.md) for clipboard and storage details.

The following protections are optional.

- **General → Clear copied text after 60 seconds** clears SnapOCR's last copy while the app is running, provided nothing else has been copied since.
- **History → Require authentication to view history** hides recent captures and asks for macOS authentication before opening the list. Closing the window locks it again.
- **History → Rotate Key…** re-encrypts the entire history after authentication. Choose **Keychain** for a transferable key or **This Mac only (Secure Enclave)** to bind it to the current Mac. Before moving to another Mac, rotate back to **Keychain** on the original Mac and make a new backup. A device-bound backup cannot be restored on a different Mac.

## Tech Stack

| Component | Technology |
|-----------|-----------|
| Language | Swift 6 (language mode 6.0, Swift 6.4 toolchain in Xcode 27) |
| Architecture | MVVM + Service layer |
| UI | SwiftUI + NSMenu/NSHostingView hybrid (deployment target macOS 26.0) |
| OCR | Apple VisionKit (ImageAnalyzer) |
| Screen Capture | ScreenCaptureKit |
| Global Hotkey | Carbon API (RegisterEventHotKey) |
| Data | SwiftData |
| Auto-Update | Sparkle 2.11.0 (Swift Package Manager) |
| Linters | SwiftLint, actionlint and ShellCheck |
| Testing | Swift Testing |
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
  -resultBundlePath "$results" CODE_SIGNING_ALLOWED=NO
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
