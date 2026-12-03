#if DEBUG
import CoreFoundation
import Foundation
import SwiftUI

/// Every key the app has written to its persistent UserDefaults domain.
struct DevDefaultsView: View {
    @State private var entries: [DevDefaultEntry] = []
    @State private var query = ""
    @State private var pendingDelete: DevDefaultEntry?

    private var filtered: [DevDefaultEntry] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return entries }
        return entries.filter { $0.key.lowercased().contains(needle) || $0.text.lowercased().contains(needle) }
    }

    var body: some View {
        List {
            if entries.isEmpty {
                Text("No keys are stored in the app's domain.")
                    .foregroundStyle(CloveColors.secondaryText)
            } else if filtered.isEmpty {
                Text("No keys match “\(query)”.")
                    .foregroundStyle(CloveColors.secondaryText)
            }
            ForEach(filtered) { entry in
                DevDefaultRow(entry: entry)
                    .listRowBackground(DevStyle.cardBackground)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            pendingDelete = entry
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
            }
        }
        .scrollContentBackground(.hidden)
        .background(DevStyle.screenBackground.ignoresSafeArea())
        .navigationTitle("UserDefaults")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: "Filter keys and values")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Text("\(entries.count) keys")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(CloveColors.secondaryText)
            }
        }
        .confirmationDialog(
            pendingDelete.map { "Delete “\($0.key)”?" } ?? "",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible,
            presenting: pendingDelete
        ) { entry in
            Button("Delete", role: .destructive) { delete(entry) }
            Button("Cancel", role: .cancel) {}
        } message: { entry in
            Text("The app falls back to its default for this setting until it is written again.")
                .accessibilityLabel("Removes \(entry.key) from UserDefaults")
        }
        .onAppear(perform: reload)
    }

    private func reload() {
        let domain = UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "") ?? [:]
        entries = DevDefaultEntry.entries(from: domain)
    }

    private func delete(_ entry: DevDefaultEntry) {
        UserDefaults.standard.removeObject(forKey: entry.key)
        reload()
        DevMenu.shared.notify("Deleted \(entry.key)", style: .info)
    }
}

private struct DevDefaultRow: View {
    let entry: DevDefaultEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(entry.key)
                    .font(.subheadline.weight(.semibold).monospaced())
                    .foregroundStyle(CloveColors.primaryText)
                    .textSelection(.enabled)
                Spacer(minLength: 4)
                Text(entry.kind)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(DevStyle.accent)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(DevStyle.accent.opacity(0.12), in: Capsule())
            }
            Text(entry.text)
                .font(.caption.monospaced())
                .foregroundStyle(CloveColors.secondaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        }
        .padding(.vertical, 4)
    }
}

/// One persisted key with a readable type and value.
struct DevDefaultEntry: Identifiable, Equatable {
    let key: String
    let kind: String
    let text: String

    var id: String { key }

    /// Entries sorted by key. Values are formatted for reading, not for round-tripping.
    static func entries(from domain: [String: Any]) -> [DevDefaultEntry] {
        domain.keys.sorted().map { key in
            let (type, text) = describe(domain[key] ?? NSNull())
            return DevDefaultEntry(key: key, kind: type, text: text)
        }
    }

    /// The type label and display text for one stored value.
    static func describe(_ value: Any) -> (type: String, text: String) {
        switch value {
        case let date as Date:
            return ("Date", date.formatted(date: .abbreviated, time: .standard))
        case let data as Data:
            return ("Data", "\(data.count) bytes")
        case let string as String:
            if let pretty = DevJSON.prettyPrinted(string) {
                return ("JSON string", pretty)
            }
            return ("String", string.isEmpty ? "(empty)" : string)
        case let number as NSNumber:
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                return ("Bool", number.boolValue ? "true" : "false")
            }
            if ["f", "d"].contains(String(cString: number.objCType)) {
                return ("Double", "\(number.doubleValue)")
            }
            return ("Int", "\(number.int64Value)")
        case let array as [Any]:
            return ("Array (\(array.count))", pretty(array, indent: ""))
        case let dictionary as [String: Any]:
            return ("Dictionary (\(dictionary.count))", pretty(dictionary, indent: ""))
        default:
            return (String(describing: type(of: value)), "\(value)")
        }
    }

    /// Multi-line text for nested values, indented two spaces per level.
    private static func pretty(_ value: Any, indent: String) -> String {
        switch value {
        case let array as [Any]:
            guard !array.isEmpty else { return "[]" }
            return array.map { item in
                let (_, text) = describe(item)
                let multiline = text.contains("\n")
                return multiline ? "\(indent)- " + text.replacingOccurrences(of: "\n", with: "\n\(indent)  ")
                                 : "\(indent)- \(text)"
            }.joined(separator: "\n")
        case let dictionary as [String: Any]:
            guard !dictionary.isEmpty else { return "{}" }
            return dictionary.keys.sorted().map { key in
                let (_, text) = describe(dictionary[key] ?? NSNull())
                let multiline = text.contains("\n")
                return multiline ? "\(indent)\(key):\n\(indent)  " + text.replacingOccurrences(of: "\n", with: "\n\(indent)  ")
                                 : "\(indent)\(key): \(text)"
            }.joined(separator: "\n")
        default:
            return describe(value).text
        }
    }
}
#endif
