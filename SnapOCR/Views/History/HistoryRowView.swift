//
//  HistoryRowView.swift
//  SnapOCR
//

import SwiftUI

@MainActor
struct HistoryRowView: View {
    let record: CaptureRecord
    let settingsService: SettingsService
    let isCopied: Bool
    let isEditing: Bool
    let isSelected: Bool
    let onCopy: () -> Void
    let onDelete: () -> Void

    private var bundle: Bundle { settingsService.localizationBundle }

    @State private var isExpanded: Bool
    @State private var isTruncated: Bool
    @State private var isHoveringDelete: Bool

    init(
        record: CaptureRecord,
        settingsService: SettingsService,
        isCopied: Bool,
        isEditing: Bool,
        isSelected: Bool,
        onCopy: @escaping () -> Void,
        onDelete: @escaping () -> Void
    ) {
        self.record = record
        self.settingsService = settingsService
        self.isCopied = isCopied
        self.isEditing = isEditing
        self.isSelected = isSelected
        self.onCopy = onCopy
        self.onDelete = onDelete
        isExpanded = false
        isTruncated = false
        isHoveringDelete = false
    }

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            if isEditing {
                Image(
                    systemName: isSelected
                        ? "checkmark.circle.fill"
                        : "circle"
                )
                .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                .frame(width: 16)
            }

            HStack(alignment: .top, spacing: 8) {
                if !isEditing {
                    Image(
                        systemName: isCopied
                            ? "checkmark.circle.fill"
                            : "doc.on.clipboard"
                    )
                    .foregroundStyle(
                        isCopied ? Color.success : .secondary
                    )
                    .frame(width: 16)
                    .onTapGesture(perform: onCopy)
                    .accessibilityAddTraits(.isButton)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(record.text)
                        .lineLimit(isExpanded ? nil : 3)
                        .fixedSize(
                            horizontal: false,
                            vertical: isExpanded
                        )
                        .font(.body)
                        .frame(
                            maxWidth: .infinity,
                            alignment: .leading
                        )
                        .contentShape(Rectangle())
                        .onTapGesture(perform: onCopy)
                        .accessibilityAddTraits(.isButton)
                        .background {
                            // 展開中は切り詰められないので判定を止め、閉じたときにボタンがちらつかないよう前回の結果を残す
                            if !isExpanded { truncationDetector }
                        }

                    if isTruncated || isExpanded {
                        HistoryExpansionButton(isExpanded: $isExpanded, bundle: bundle)
                    }

                    RelativeTimeText(date: record.timestamp, locale: settingsService.locale)
                        .font(.caption)
                        .foregroundStyle(.primary.opacity(0.8))
                        .onTapGesture(perform: onCopy)
                        .accessibilityAddTraits(.isButton)
                }
                .animation(.easeInOut(duration: 0.25), value: isExpanded)
            }

            if !isEditing {
                Button(action: onDelete) {
                    Image(systemName: "trash")
                        .foregroundStyle(isHoveringDelete ? .red : .secondary)
                }
                .buttonStyle(.plain)
                .onHover(perform: $isHoveringDelete.setHover)
                // 行の要素に統合されると、行を押す操作が削除になり、ヒントも行に漏れる。削除は行の操作として提供する
                .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(record.text)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, onCopy)
        .accessibilityActions {
            // 編集中の onCopy は選択の切り替えになるので、コピーとしては出さない
            if !isEditing {
                Button(
                    String(
                        localized: "Copy text",
                        bundle: bundle,
                        comment: "Accessibility label for copy button in history row"
                    ),
                    action: onCopy
                )
                Button(
                    String(
                        localized: "Delete record",
                        bundle: bundle,
                        comment: "Accessibility label for delete button in history row"
                    ),
                    action: onDelete
                )
            }
        }
    }

    /// 全文の高さが、行数を制限した本文の高さに収まるかで切り詰めを判定する。
    private var truncationDetector: some View {
        ViewThatFits(in: .vertical) {
            Text(record.text)
                .font(.body)
                .hidden()
                .onAppear { isTruncated = false }
            Color.clear
                .onAppear { isTruncated = true }
        }
    }
}

struct HistoryExpansionButton: View {
    @Binding var isExpanded: Bool
    let bundle: Bundle

    var title: String {
        isExpanded
            ? String(localized: "Close", bundle: bundle, comment: "Button to collapse expanded history text")
            : String(localized: "Show all", bundle: bundle, comment: "Button to expand truncated history text")
    }

    var body: some View {
        Button(title, action: toggle)
            .font(.caption)
            .foregroundStyle(Color.accentColor)
            .buttonStyle(.plain)
    }

    func toggle() {
        isExpanded.toggle()
    }
}
