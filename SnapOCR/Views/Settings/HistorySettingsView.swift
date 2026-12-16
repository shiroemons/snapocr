//
//  HistorySettingsView.swift
//  SnapOCR
//

import CryptoKit
import SwiftUI

/// 削除が発生する設定変更は、確認が済むまで保存済みの値に反映しない。
@Observable
@MainActor
final class HistoryPreferences {
    let settingsService: SettingsService
    let historyService: HistoryService
    var showingDeleteConfirmation = false
    var showingDisableConfirmation = false
    var showingRotationConfirmation = false
    var rotationFailed = false
    private(set) var pendingMaxCount: Int?

    init(settingsService: SettingsService, historyService: HistoryService) {
        self.settingsService = settingsService
        self.historyService = historyService
    }

    var historyEnabled: Bool {
        get { settingsService.isHistoryEnabled }
        set {
            if !newValue, historyService.recordCount() > 0 {
                showingDisableConfirmation = true
            } else {
                settingsService.isHistoryEnabled = newValue
            }
        }
    }

    var locked: Bool {
        get { settingsService.locksHistory }
        set { settingsService.changeHistoryLock(newValue) }
    }

    func disableAndDelete() {
        historyService.deleteAll()
        disableSaving()
    }

    func disableSaving() {
        settingsService.isHistoryEnabled = false
    }

    var maxCount: Int {
        get { pendingMaxCount ?? settingsService.maxHistoryCount }
        set {
            if historyService.recordCount() > newValue {
                pendingMaxCount = newValue
            } else {
                applyMaxHistoryCount(newValue)
            }
        }
    }

    var confirmingLimit: Bool {
        get { pendingMaxCount != nil }
        set {
            if !newValue { pendingMaxCount = nil }
        }
    }

    func confirmLimit() {
        guard let pendingMaxCount else { return }
        applyMaxHistoryCount(pendingMaxCount)
    }

    private func applyMaxHistoryCount(_ limit: Int) {
        pendingMaxCount = nil
        settingsService.maxHistoryCount = limit
        historyService.trimToLimit(settingsService.maxHistoryCount)
    }

    func requestDeleteAll() {
        showingDeleteConfirmation = true
    }

    func requestRotation() { showingRotationConfirmation = true }

    func useDeviceKey() { rotate(deviceOnly: true) }

    func usePortableKey() { rotate(deviceOnly: false) }

    private func rotate(deviceOnly: Bool) {
        settingsService.authenticateHistory {
            do {
                try self.historyService.rotateKey(deviceOnly: deviceOnly)
            } catch {
                self.rotationFailed = true
            }
        }
    }
}

@MainActor
struct HistorySettingsView: View {
    @State private var preferences: HistoryPreferences
    let onShowHistory: () -> Void

    init(preferences: HistoryPreferences, onShowHistory: @escaping () -> Void) {
        _preferences = State(initialValue: preferences)
        self.onShowHistory = onShowHistory
    }

    private var bundle: Bundle { preferences.settingsService.localizationBundle }
    private static let maxCountOptions = [50, 100, 200, 500]

    var body: some View {
        Form {
            storageSection
            encryptionSection
            managementSection
        }
        .formStyle(.grouped)
        .padding()
    }

    // MARK: - Storage

    private var storageSection: some View {
        Section(String(localized: "Storage", bundle: bundle, comment: "History storage section header")) {
            Toggle(
                String(localized: "Require authentication to view history", bundle: bundle),
                isOn: $preferences.locked
            )
            .disabled(preferences.settingsService.authenticating)
            Toggle(
                String(localized: "Save OCR History", bundle: bundle, comment: "Toggle for history saving"),
                isOn: $preferences.historyEnabled
            )
            .confirmationDialog(
                String(
                    localized: "Turn Off OCR History?",
                    bundle: bundle,
                    comment: "Confirmation title when turning off history while records exist"
                ),
                isPresented: $preferences.showingDisableConfirmation
            ) {
                Button(
                    String(
                        localized: "Delete History",
                        bundle: bundle,
                        comment: "Button to delete existing history and turn off history saving"
                    ),
                    role: .destructive,
                    action: preferences.disableAndDelete
                )
                Button(
                    String(
                        localized: "Keep History",
                        bundle: bundle,
                        comment: "Button to keep existing history and turn off history saving"
                    ),
                    action: preferences.disableSaving
                )
            } message: {
                Text(
                    String(
                        localized: "You can delete the saved history or keep it. Deleted history cannot be restored.",
                        bundle: bundle,
                        comment: "Confirmation message when turning off history while records exist"
                    )
                )
            }

            Text(
                String(
                    localized: "Save recognized text from screen captures for later reference.",
                    bundle: bundle,
                    comment: "History storage description"
                )
            )
            .font(.caption)
            .foregroundStyle(Color.supportingText)

            if preferences.historyEnabled {
                Picker(
                    String(localized: "Maximum History Count", bundle: bundle, comment: "Picker for max history count"),
                    selection: $preferences.maxCount
                ) {
                    ForEach(Self.maxCountOptions, id: \.self) { count in
                        Text(count, format: .number)
                            .tag(count)
                    }
                }
                .confirmationDialog(
                    String(
                        localized: "Lower the History Limit?",
                        bundle: bundle,
                        comment: "Confirmation title when a lower history limit would delete records"
                    ),
                    isPresented: $preferences.confirmingLimit,
                    presenting: preferences.pendingMaxCount
                ) { _ in
                    Button(
                        String(
                            localized: "Lower Limit and Delete",
                            bundle: bundle,
                            comment: "Button to apply a lower history limit and delete older records"
                        ),
                        role: .destructive,
                        action: preferences.confirmLimit
                    )
                } message: { newLimit in
                    Text(
                        String(
                            localized: """
                            Only the \(newLimit) most recent records will be kept. \
                            Older records will be permanently deleted.
                            """,
                            bundle: bundle,
                            comment: "Confirmation message when a lower history limit would delete records"
                        )
                    )
                }
            }
        }
    }

    private var encryptionSection: some View {
        Section {
            LabeledContent(String(localized: "History key", bundle: bundle)) {
                Text(preferences.historyService.deviceBound
                    ? String(localized: "This Mac only (Secure Enclave)", bundle: bundle)
                    : String(localized: "Keychain", bundle: bundle))
                    .foregroundStyle(Color.supportingText)
                Button(String(localized: "Rotate Key…", bundle: bundle), action: preferences.requestRotation)
                    .disabled(!preferences.historyService.isPersistent || preferences.settingsService.authenticating)
            }
            .confirmationDialog(
                String(localized: "Re-encrypt all history with a new key?", bundle: bundle),
                isPresented: $preferences.showingRotationConfirmation,
                titleVisibility: .visible
            ) {
                Button(
                    String(localized: "This Mac only (Secure Enclave)", bundle: bundle),
                    action: preferences.useDeviceKey
                )
                .disabled(!SecureEnclave.isAvailable)
                Button(String(localized: "Keychain", bundle: bundle), action: preferences.usePortableKey)
            } message: {
                Text(String(
                    localized: "Secure Enclave keys cannot move to another Mac. Old keys are kept for backups.",
                    bundle: bundle
                ))
            }
            .alert(
                String(localized: "Key rotation failed. Your original history is unchanged.", bundle: bundle),
                isPresented: $preferences.rotationFailed
            ) {}
        }
    }

    // MARK: - Management

    private var managementSection: some View {
        Section(String(localized: "Management", bundle: bundle, comment: "History management section header")) {
            HStack {
                Spacer()
                Button(action: onShowHistory) {
                    Text(
                        String(
                            localized: "Show All History",
                            bundle: bundle,
                            comment: "Button to open history window from settings"
                        )
                    )
                }
                .modifier(SettingsActionStyle())
                .accessibilityHint(String(
                    localized: "Show all OCR history in a separate window",
                    bundle: bundle,
                    comment: "Accessibility hint for the button that opens the full history window"
                ))
            }
            HStack {
                Spacer()
                Button(role: .destructive, action: preferences.requestDeleteAll) {
                    Text(
                        String(localized: "Delete All History", bundle: bundle, comment: "Button to delete all history")
                    )
                }
                .accessibilityHint(String(
                    localized: "Delete all OCR history permanently",
                    bundle: bundle,
                    comment: "Accessibility hint for the destructive button that deletes all history"
                ))
                .confirmationDialog(
                    String(localized: "Delete All History?", bundle: bundle, comment: "Delete confirmation title"),
                    isPresented: $preferences.showingDeleteConfirmation
                ) {
                    Button(
                        String(localized: "Delete All", bundle: bundle, comment: "Confirm delete all button"),
                        role: .destructive,
                        action: preferences.historyService.deleteAll
                    )
                } message: {
                    Text(
                        String(
                            localized: "This action cannot be undone.",
                            bundle: bundle,
                            comment: "Delete confirmation message"
                        )
                    )
                }
            }
        }
    }
}
