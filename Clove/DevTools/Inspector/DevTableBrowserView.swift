#if DEBUG
import SwiftUI

/// The newest rows of one table, as cards of `column: value` lines.
struct DevTableBrowserView: View {
    let table: String
    var queries: DevInspectorQueries = .production

    @State private var rows: [DevTableRow] = []
    @State private var totalCount = 0
    @State private var query = ""
    @State private var loadError: String?

    /// Long JSON cells start collapsed past this many characters of pretty-printed text.
    private static let collapseThreshold = 120

    private var filteredRows: [DevTableRow] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return rows }
        return rows.filter { row in
            row.cells.contains { cell in
                cell.name.lowercased().contains(needle) || cell.value.displayText.lowercased().contains(needle)
            }
        }
    }

    var body: some View {
        DevScreen(table) {
            if let loadError {
                DevCard {
                    Text(loadError)
                        .font(.footnote)
                        .foregroundStyle(CloveColors.error)
                }
            } else if rows.isEmpty {
                DevCard {
                    Text("This table is empty.")
                        .foregroundStyle(CloveColors.secondaryText)
                }
            } else {
                if totalCount > rows.count {
                    Text("Showing the newest \(rows.count) of \(totalCount) rows.")
                        .font(.caption)
                        .foregroundStyle(CloveColors.secondaryText)
                        .padding(.horizontal, 4)
                }
                if filteredRows.isEmpty {
                    Text("No loaded rows match “\(query)”.")
                        .font(.footnote)
                        .foregroundStyle(CloveColors.secondaryText)
                        .frame(maxWidth: .infinity)
                }
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(filteredRows) { row in
                        DevRowCard(row: row, collapseThreshold: Self.collapseThreshold)
                    }
                }
            }
        }
        .searchable(text: $query, prompt: "Filter rows")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Text("\(totalCount) total")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(CloveColors.secondaryText)
            }
        }
        .onAppear(perform: load)
    }

    private func load() {
        do {
            totalCount = try queries.rowCount(in: table)
            rows = try queries.rows(in: table)
            loadError = nil
        } catch {
            loadError = "Couldn't read \(table): \(error.localizedDescription)"
        }
    }
}

private struct DevRowCard: View {
    let row: DevTableRow
    let collapseThreshold: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(row.cells) { cell in
                DevCellLine(cell: cell, collapseThreshold: collapseThreshold)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DevStyle.cardBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

private struct DevCellLine: View {
    let cell: DevCell
    let collapseThreshold: Int

    @State private var expanded = false

    var body: some View {
        let text = cell.value.displayText
        if cell.value.isJSON && text.count > collapseThreshold {
            DisclosureGroup(isExpanded: $expanded) {
                Text(text)
                    .font(.caption.monospaced())
                    .foregroundStyle(CloveColors.primaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            } label: {
                Text("\(cell.name): \(text.first == "[" ? "[…]" : "{…}") (\(text.count) chars)")
                    .font(.caption.monospaced())
                    .foregroundStyle(CloveColors.secondaryText)
            }
        } else {
            Text("\(cell.name): \(text)")
                .font(.caption.monospaced())
                .foregroundStyle(CloveColors.primaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        }
    }
}
#endif
