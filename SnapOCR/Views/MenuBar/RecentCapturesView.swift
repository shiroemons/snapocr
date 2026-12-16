//
//  RecentCapturesView.swift
//  SnapOCR
//

import SwiftData
import SwiftUI

/// メニューバーパネル内の最近のキャプチャ履歴セクション。
/// 直近5件のOCR結果を表示し、クリックで再コピーできる。
@MainActor
struct RecentCapturesView: View {
    private static let textLineLimit = 5
    private static let hoverBackgroundColor = Color.accentColor.opacity(0.10)

    let settingsService: SettingsService
    let historyService: HistoryService
    let onShowHistory: () -> Void

    private var bundle: Bundle { settingsService.localizationBundle }

    @State private var copyFeedback: CopyFeedback
    @State private var hoveredRecordID: PersistentIdentifier?
    @State private var isHoveringShowAll: Bool

    init(settingsService: SettingsService, historyService: HistoryService, onShowHistory: @escaping () -> Void) {
        self.settingsService = settingsService
        self.historyService = historyService
        self.onShowHistory = onShowHistory
        copyFeedback = CopyFeedback()
        isHoveringShowAll = false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(String(localized: "Recent Captures", bundle: bundle, comment: "Section header for recent captures"))
                .font(.caption)
                .fontWeight(.semibold)
                .foregroundStyle(Color.supportingText)
                .padding(.horizontal, 12)

            // オフにしたのに消えていないと誤解されないよう、保存済みの履歴も出さない
            if settingsService.isHistoryEnabled {
                if settingsService.locksHistory {
                    placeholder(String(localized: "History is locked", bundle: bundle))
                } else if historyService.recentRecords.isEmpty {
                    emptyState
                } else {
                    recentList
                }

                showAllButton
            } else {
                historyOffState
            }
        }
        .padding(.vertical, 4)
        .onDisappear { hoveredRecordID = nil; isHoveringShowAll = false; copyFeedback.reset() }
    }

    // MARK: - Empty State

    private var emptyState: some View {
        placeholder(
            String(
                localized: "No captures yet",
                bundle: bundle,
                comment: "Placeholder text when no capture history exists"
            )
        )
    }

    private var historyOffState: some View {
        placeholder(
            String(
                localized: "History is turned off",
                bundle: bundle,
                comment: "Placeholder text in recent captures when history is disabled"
            )
        )
    }

    private func placeholder(_ text: String) -> some View {
        HStack {
            Spacer()
            Text(text)
                .font(.caption)
                .foregroundStyle(Color.supportingText)
            Spacer()
        }
        .padding(.vertical, 16)
    }

    // MARK: - Recent List

    private var recentList: some View {
        VStack(spacing: 0) {
            ForEach(historyService.recentRecords) { record in
                Button(action: copyFeedback.copyAction(for: record, settings: settingsService)) {
                    let isCopied = copyFeedback.copiedRecordID == record.persistentModelID
                    HStack(spacing: 8) {
                        Image(systemName: isCopied ? "checkmark.circle.fill" : "doc.on.clipboard")
                            .foregroundStyle(isCopied ? Color.success : .secondary)
                            .frame(width: 14)
                            .font(.caption)
                            .accessibilityHidden(true)

                        Text(record.text)
                            .lineLimit(Self.textLineLimit)
                            .truncationMode(.tail)
                            .font(.caption)
                            .frame(
                                maxWidth: .infinity,
                                alignment: .leading
                            )

                        RelativeTimeText(date: record.timestamp, locale: settingsService.locale)
                            .font(.caption2)
                            .foregroundStyle(Color.supportingText)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(record.text)
                .accessibilityHint(
                    String(
                        localized: "Copies this text to the clipboard",
                        bundle: bundle,
                        comment: "Accessibility hint for recent capture item button"
                    )
                )
                .onHover(perform: $hoveredRecordID.hoverAction(for: record.persistentModelID))
                .background(
                    hoveredRecordID == record.persistentModelID
                        ? Self.hoverBackgroundColor
                        : Color.clear
                )
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .help(record.text)
            }
        }
    }

    // MARK: - Show All

    private var showAllButton: some View {
        Button(action: onShowHistory) {
            Text(
                String(localized: "Show All History...", bundle: bundle, comment: "Button to open full history window")
            )
            .underline(isHoveringShowAll)
            .font(.caption)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.accentColor)
        .onHover(perform: $isHoveringShowAll.setHover)
    }
}
