//
//  HistoryListView.swift
//  SnapOCR
//

import SwiftData
import SwiftUI

@Observable
@MainActor
final class HistorySelection {
    var searchText = ""
    private(set) var isEditing = false
    private(set) var selectedIDs: Set<PersistentIdentifier> = []
    var showDeleteAllConfirmation = false

    func clearSearch() {
        searchText = ""
    }

    func toggleEditing() {
        isEditing.toggle()
        if !isEditing { selectedIDs.removeAll() }
    }

    func toggle(_ ids: Set<PersistentIdentifier>) {
        if ids.isSubset(of: selectedIDs) {
            selectedIDs.subtract(ids)
        } else {
            selectedIDs.formUnion(ids)
        }
    }

    func requestDeleteAll() {
        showDeleteAllConfirmation = true
    }

    func deselect(_ ids: Set<PersistentIdentifier>) {
        selectedIDs.subtract(ids)
    }

    // 絞り込みで隠れた選択は維持し、件数表示と選択削除の対象からは外す。
    func visibleSelection(in ids: Set<PersistentIdentifier>) -> Set<PersistentIdentifier> {
        selectedIDs.intersection(ids)
    }
}

@MainActor
struct HistoryListView: View {
    let settingsService: SettingsService
    let historyService: HistoryService
    @Bindable var selection = HistorySelection()
    var copyFeedback = CopyFeedback()

    private var bundle: Bundle { settingsService.localizationBundle }
    private var isEditing: Bool { selection.isEditing }
    private var searchText: String { selection.searchText }

    var body: some View {
        let records = historyService.fetchAll(searchText: searchText)
        VStack(spacing: 0) {
            searchField(records: records)
            if records.isEmpty {
                emptyState
            } else {
                rows(for: records)
            }
        }
        .modifier(WindowBackdrop(settings: settingsService))
        .confirmationDialog(
            String(
                localized: "Delete All History",
                bundle: bundle,
                comment: "Confirmation dialog title for delete all"
            ),
            isPresented: $selection.showDeleteAllConfirmation,
            titleVisibility: .visible
        ) {
            Button(
                String(localized: "Delete All", bundle: bundle, comment: "Confirmation button to delete all history"),
                role: .destructive,
                action: deleteAll
            )
        } message: {
            Text(
                String(
                    localized: "This will permanently delete all OCR history.",
                    bundle: bundle,
                    comment: "Confirmation dialog message for delete all"
                )
            )
        }
        .onDisappear(perform: copyFeedback.reset)
    }
}

// MARK: - Search

extension HistoryListView {
    private func searchField(records: [CaptureRecord]) -> some View {
        let prompt = String(localized: "Search history...", bundle: bundle, comment: "History search placeholder")
        return HStack(spacing: 0) {
            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(Color.accentColor)
                TextField(
                    prompt,
                    text: $selection.searchText,
                    prompt: Text(prompt).foregroundStyle(Color.supportingText)
                )
                .textFieldStyle(.plain)
                if !searchText.isEmpty {
                    Button(action: selection.clearSearch) {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(
                        String(
                            localized: "Clear search",
                            bundle: bundle,
                            comment: "Accessibility label for clear search button"
                        )
                    )
                }
            }
            .padding(8)

            Divider()
                .frame(height: 20)
                .accessibilityHidden(true)

            editModeButton(records: records)
        }
        .modifier(HistoryBarStyle())
    }

    private func editModeButton(records: [CaptureRecord]) -> some View {
        Button(action: selection.toggleEditing) {
            if isEditing {
                Text(String(localized: "Done", bundle: bundle, comment: "Exit edit mode button"))
            } else {
                Text(String(localized: "Select", bundle: bundle, comment: "Enter edit mode button"))
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.accentColor.mix(with: .primary, by: 0.7))
        // 編集中に全件が消えても編集モードを抜けられるよう、編集中は無効にしない
        .disabled(records.isEmpty && !isEditing)
        .frame(width: 60)
        .accessibilityLabel(
            isEditing
                ? String(
                    localized: "Done selecting",
                    bundle: bundle,
                    comment: "Accessibility label for done button in edit mode"
                )
                : String(
                    localized: "Select items",
                    bundle: bundle,
                    comment: "Accessibility label for select button"
                )
        )
    }
}

// MARK: - Empty State

extension HistoryListView {
    private var emptyState: some View {
        ContentUnavailableView {
            Label(
                String(localized: "No History", bundle: bundle, comment: "Empty history title"),
                systemImage: "clock.arrow.circlepath"
            )
            .foregroundStyle(Color.primary)
        } description: {
            if searchText.isEmpty {
                Text(
                    String(
                        localized: "Captured text will appear here.",
                        bundle: bundle,
                        comment: "Empty history description"
                    )
                )
                .foregroundStyle(Color.supportingText)
            } else {
                Text(
                    String(localized: "No results for \"\(searchText)\".", bundle: bundle, comment: "No search results")
                )
                .foregroundStyle(Color.supportingText)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Records List

extension HistoryListView {
    func rows(for records: [CaptureRecord]) -> HistoryRows {
        HistoryRows(
            records: records, selection: selection, settingsService: settingsService,
            historyService: historyService, copyFeedback: copyFeedback
        )
    }

    func deleteAll() {
        historyService.deleteAll()
        selection.deselect(selection.selectedIDs)
    }
}

/// 一覧の行番号と一括操作の対象は、同じ検索結果から決める。
@MainActor
struct HistoryRows: View {
    @Environment(\.controlMaterial) private var material
    let records: [CaptureRecord]
    let selection: HistorySelection
    let settingsService: SettingsService
    let historyService: HistoryService
    let copyFeedback: CopyFeedback

    private var bundle: Bundle { settingsService.localizationBundle }
    private var visibleIDs: Set<PersistentIdentifier> { Set(records.map(\.persistentModelID)) }

    var body: some View {
        VStack(spacing: 0) {
            List {
                ForEach(records) { record in
                    let row = row(for: record)
                    row.contextMenu {
                        Button(
                            String(localized: "Copy", bundle: bundle, comment: "Context menu copy"),
                            action: copyFeedback.copyAction(for: record, settings: settingsService)
                        )
                        Divider()
                        Button(
                            String(localized: "Delete", bundle: bundle, comment: "Context menu delete"),
                            role: .destructive,
                            action: row.onDelete
                        )
                    }
                    .listRowBackground(
                        RoundedRectangle(cornerRadius: material == .glass ? 12 : 0)
                            .fill(Color.accentColor.opacity(row.isSelected ? 0.12 : 0))
                            .padding(.horizontal, material == .glass ? 8 : 0)
                    )
                }
                .onDelete(perform: delete)
            }
            .listStyle(.inset)
            .scrollContentBackground(material == .glass ? .hidden : .automatic)

            if selection.isEditing {
                editingToolbar
            }
        }
    }

    private var editingToolbar: some View {
        let visibleSelection = selection.visibleSelection(in: visibleIDs)
        let isAllSelected = visibleSelection.count == records.count

        return HStack {
            Button(role: .destructive, action: deleteSelected) {
                Text(
                    String(
                        localized: "Delete \(visibleSelection.count) Selected",
                        bundle: bundle,
                        comment: "Delete selected items button"
                    )
                )
            }
            .disabled(visibleSelection.isEmpty)
            .accessibilityLabel(
                String(
                    localized: "Delete \(visibleSelection.count) selected items",
                    bundle: bundle,
                    comment: "Accessibility label for delete selected button"
                )
            )

            Spacer()

            selectAllButton(isAllSelected: isAllSelected)

            Button(role: .destructive, action: selection.requestDeleteAll) {
                Text(String(localized: "Delete All", bundle: bundle, comment: "Delete all history button"))
            }
            .disabled(records.isEmpty)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .modifier(HistoryBarStyle())
    }

    private func selectAllButton(isAllSelected: Bool) -> some View {
        Button(action: toggleAll) {
            if isAllSelected {
                Text(String(localized: "Deselect All", bundle: bundle, comment: "Deselect all items button"))
            } else {
                Text(String(localized: "Select All", bundle: bundle, comment: "Select all items button"))
            }
        }
        .accessibilityLabel(
            isAllSelected
                ? String(
                    localized: "Deselect all items",
                    bundle: bundle,
                    comment: "Accessibility label for deselect all button"
                )
                : String(
                    localized: "Select all items",
                    bundle: bundle,
                    comment: "Accessibility label for select all button"
                )
        )
    }
}

// MARK: - Actions

extension HistoryRows {
    func row(for record: CaptureRecord) -> HistoryRowView {
        let id = record.persistentModelID
        return HistoryRowView(
            record: record,
            settingsService: settingsService,
            isCopied: copyFeedback.copiedRecordID == id,
            isEditing: selection.isEditing,
            isSelected: selection.selectedIDs.contains(id),
            onCopy: {
                if selection.isEditing {
                    selection.toggle([id])
                } else {
                    copyFeedback.copy(record, settings: settingsService)
                }
            },
            onDelete: {
                historyService.delete(record)
                selection.deselect([id])
            }
        )
    }

    func toggleAll() {
        selection.toggle(visibleIDs)
    }

    func delete(_ offsets: IndexSet) {
        deleteIDs(Set(offsets.map { records[$0].persistentModelID }))
    }

    func deleteSelected() {
        deleteIDs(selection.visibleSelection(in: visibleIDs))
    }

    private func deleteIDs(_ ids: Set<PersistentIdentifier>) {
        historyService.delete(ids: ids)
        selection.deselect(ids)
    }
}
