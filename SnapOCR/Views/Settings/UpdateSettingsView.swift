//
//  UpdateSettingsView.swift
//  SnapOCR
//

@preconcurrency import Sparkle
import SwiftUI

@MainActor
struct UpdateSettingsView: View {
    let settingsService: SettingsService
    let updater: SPUUpdater

    // SPUUpdater は Observation に対応していないので、KVO の値を状態に写して再描画につなげる
    @State private var canCheckForUpdates = false
    @State private var automaticallyChecksForUpdates = false
    @State private var allowsAutomaticUpdates = false
    @State private var lastUpdateCheckDate: Date?

    init(settingsService: SettingsService, updater: SPUUpdater, lastUpdateCheckDate: Date? = nil) {
        self.settingsService = settingsService
        self.updater = updater
        _lastUpdateCheckDate = State(initialValue: lastUpdateCheckDate)
    }

    private var bundle: Bundle { settingsService.localizationBundle }

    static func preference<Root: AnyObject, Value>(
        _ updater: Root, _ key: ReferenceWritableKeyPath<Root, Value>
    ) -> Binding<Value> {
        Binding(get: { updater[keyPath: key] }, set: { updater[keyPath: key] = $0 })
    }

    static func canInstallAutomatically(checks: Bool, allowed: Bool) -> Bool {
        checks && allowed
    }

    var body: some View {
        Form {
            Section(String(
                localized: "Automatic Updates",
                bundle: bundle,
                comment: "Section header for automatic update settings"
            )) {
                Toggle(
                    String(
                        localized: "Automatically check for updates",
                        bundle: bundle,
                        comment: "Toggle label for automatic update checks"
                    ),
                    isOn: Self.preference(updater, \.automaticallyChecksForUpdates)
                )

                Picker(
                    String(
                        localized: "Check interval",
                        bundle: bundle,
                        comment: "Picker label for update check interval"
                    ),
                    selection: Self.preference(updater, \.updateCheckInterval)
                ) {
                    Text(String(localized: "Every hour", bundle: bundle, comment: "Update check interval option"))
                        .tag(TimeInterval(3600))
                    Text(String(localized: "Every 6 hours", bundle: bundle, comment: "Update check interval option"))
                        .tag(TimeInterval(21600))
                    Text(String(localized: "Every 12 hours", bundle: bundle, comment: "Update check interval option"))
                        .tag(TimeInterval(43200))
                    Text(String(localized: "Every day", bundle: bundle, comment: "Update check interval option"))
                        .tag(TimeInterval(86400))
                    Text(String(localized: "Every week", bundle: bundle, comment: "Update check interval option"))
                        .tag(TimeInterval(604800))
                }

                Toggle(
                    String(
                        localized: "Automatically download and install updates",
                        bundle: bundle,
                        comment: "Toggle label for automatic update installation"
                    ),
                    isOn: Self.preference(updater, \.automaticallyDownloadsUpdates)
                )
                .disabled(!Self.canInstallAutomatically(
                    checks: automaticallyChecksForUpdates, allowed: allowsAutomaticUpdates
                ))
            }

            Section {
                HStack {
                    Spacer()
                    Button(String(
                        localized: "Check for Updates Now",
                        bundle: bundle,
                        comment: "Button to manually check for updates"
                    ), action: updater.checkIfAvailable)
                    .disabled(!canCheckForUpdates)
                }

                if let lastUpdateCheckDate {
                    LabeledContent(
                        String(localized: "Last checked", bundle: bundle, comment: "Label for last update check date")
                    ) {
                        Text(lastUpdateCheckDate, style: .relative)
                            .foregroundStyle(Color.supportingText)
                            .environment(\.locale, settingsService.locale)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .padding()
        .onAppear {
            lastUpdateCheckDate = updater.lastUpdateCheckDate
        }
        .onReceive(updater.publisher(for: \.canCheckForUpdates)) { newValue in
            canCheckForUpdates = newValue
            // lastUpdateCheckDate は KVO に対応していないので、更新セッションの前後で変わるこの値に合わせて読み直す
            lastUpdateCheckDate = updater.lastUpdateCheckDate
        }
        .onReceive(updater.publisher(for: \.automaticallyChecksForUpdates)) { automaticallyChecksForUpdates = $0 }
        .onReceive(updater.publisher(for: \.allowsAutomaticUpdates)) { allowsAutomaticUpdates = $0 }
    }
}
