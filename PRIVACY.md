# Privacy Policy

Last updated: 2026-12-16

## Overview

Text recognition runs entirely on your device. If Apple’s VisionKit returns no text, SnapOCR retries locally with Apple’s Vision framework. SnapOCR never uploads screenshots or recognized text.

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

Optional automatic clearing applies to new OCR results and copies from history. After 60 seconds, SnapOCR clears the clipboard if it is still running and the clipboard owner has not changed. This cannot erase copies already taken by other software or devices.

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

SnapOCR migrates plaintext and older encrypted sandbox entries on first successful open. It authenticates each entry's ID, timestamp, language codes and key generation together with the text. These fields remain readable. Authentication cannot detect deletion or restoration of an entire valid entry. Migration rebuilds the SQLite store and truncates its write-ahead log. SnapOCR cannot erase old backups or guarantee physical erasure.

**History lock** is off by default. It hides menu previews and requires macOS owner authentication to open the list or change the lock setting. It protects the app's display. The running app can still decrypt history in memory, save captures and copy recognized text. Clipboard contents, notifications and toasts are independent.

**Key rotation** requires macOS authentication. SnapOCR verifies the new Keychain item before saving the re-encrypted records. Old keys remain available for their original backups. With **This Mac only**, the Keychain holds a wrapped AES key and the Secure Enclave key's encrypted representation. The original Mac is required to unwrap it. To transfer your history, rotate back to **Keychain** on the original Mac before backing up the store and key.

### Versions 1.0.0 and earlier

Versions 1.0.0 and earlier ran without the App Sandbox and saved history to `~/Library/Application Support/default.store`. This file is not migrated automatically. The file name is generic and may belong to another app, so confirm that it is SnapOCR's before you delete it manually.

## Data Deletion

- You can clear OCR history from Settings. This does not clear your clipboard, clipboard manager or previously delivered notifications
- Moving the app to the Trash does not remove its sandbox container. To remove the data, run `brew uninstall --cask --zap snapocr` or delete `~/Library/Containers/com.shiroemons.snapocr` manually. The Keychain item (`com.shiroemons.snapocr.history`) remains separate. Remove it only if you will never need to restore encrypted history

## Open Source

SnapOCR is open source software licensed under the MIT License. You can review the complete source code at [github.com/shiroemons/snapocr](https://github.com/shiroemons/snapocr) to verify these privacy claims.

## Contact

If you have any questions about this privacy policy, please open an issue on [GitHub](https://github.com/shiroemons/snapocr/issues).
