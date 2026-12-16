# Privacy Policy

Last updated: 2026-12-16

## Overview

Text recognition runs entirely on your device using Apple's VisionKit framework (`ImageAnalyzer`). SnapOCR never uploads screenshots or recognized text.

## Data Collection

**SnapOCR does not collect any personal data.**

### What SnapOCR processes

- **Screen captures**: Captured images are processed in memory only and are never saved to disk
- **OCR results**: Recognized text is copied to the system clipboard. It is also stored locally if the history feature is enabled (see [Data Storage](#data-storage))
- **App settings**: Your preferences (hotkey, notification settings, etc.) are stored locally
- **Notifications**: By default, a notification shows only the number of copied characters. Enabling previews displays up to 100 characters in Notification Center. The separate Screen Toast option is off by default and can display up to 500 characters on screen, including during screen sharing

### What SnapOCR does NOT do

- Does not send captured images or OCR results to any server
- Does not collect usage analytics or crash reports
- Does not track your behavior
- Does not access your files, contacts, or other personal information

## Clipboard

SnapOCR places OCR text on the system clipboard so you can paste it. Once it is there, other software can read it. If you use a clipboard manager or Universal Clipboard, the text may reach that software or your other devices. SnapOCR does not control this.

## Network Access

Sparkle checks for updates by requesting a signed feed over HTTPS and downloads updates from GitHub Releases. These requests expose the network address and standard request metadata to the hosting services. They do not contain screenshots, OCR history or clipboard contents.

## Permissions

SnapOCR requires the following macOS permissions:

| Permission | Purpose |
|-----------|---------|
| Screen Recording | Required to capture screen regions for OCR processing |
| Notifications | Optional, used to notify when text is copied to clipboard |
| Outgoing Network | Used for Sparkle update checks and downloads |

## Data Storage

SnapOCR runs in the App Sandbox and keeps its data in its sandbox container:

- **OCR history**: `~/Library/Containers/com.shiroemons.snapocr/Data/Library/Application Support/default.store`. SnapOCR encrypts each OCR text entry using AES-256-GCM. Timestamps and language codes remain readable. History is on by default. Turning it off stops saving new results, and you can choose to delete the existing history when you do
- **Settings**: `~/Library/Containers/com.shiroemons.snapocr/Data/Library/Preferences/com.shiroemons.snapocr.plist`

SnapOCR itself never transmits this data. See [Clipboard](#clipboard) for how copied text can leave the app.

The encryption key is stored separately in the macOS Keychain. Keep it when restoring or transferring the database. Losing the key makes encrypted history unreadable. If the history store or key cannot be opened at startup, SnapOCR warns you and keeps new history in memory until you quit. If in-memory storage also fails, SnapOCR warns you that new captures will not be saved. You can still recognize and copy text. Restore access and restart to retry.

SnapOCR encrypts existing sandbox entries when it first opens the old store successfully. Migration and deletion cannot guarantee removal of previous plaintext from SQLite journals, unused disk space or backups. Search runs on decrypted text in memory.

### Versions 1.0.0 and earlier

Versions 1.0.0 and earlier ran without the App Sandbox and saved history to `~/Library/Application Support/default.store`. This file is not migrated automatically. The file name is generic and may belong to another app, so confirm that it is SnapOCR's before you delete it manually.

## Data Deletion

- You can clear OCR history from Settings. This does not clear your clipboard, clipboard manager or previously delivered notifications
- Moving the app to the Trash does not remove its sandbox container. To remove the data, run `brew uninstall --cask --zap snapocr` or delete `~/Library/Containers/com.shiroemons.snapocr` manually. The Keychain item (`com.shiroemons.snapocr.history`) remains separate. Remove it only if you will never need to restore encrypted history

## Open Source

SnapOCR is open source software licensed under the MIT License. You can review the complete source code at [github.com/shiroemons/snapocr](https://github.com/shiroemons/snapocr) to verify these privacy claims.

## Contact

If you have any questions about this privacy policy, please open an issue on [GitHub](https://github.com/shiroemons/snapocr/issues).
