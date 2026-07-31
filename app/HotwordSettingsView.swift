import SwiftUI

struct HotwordSettingsView: View {
    @ObservedObject var store: HotwordStore

    var body: some View {
        Form {
            Section {
                if store.mappings.isEmpty {
                    Text("No replacements yet")
                        .foregroundStyle(.secondary)
                }
                ForEach($store.mappings) { $mapping in
                    HStack(spacing: 10) {
                        Toggle("", isOn: $mapping.isEnabled)
                            .labelsHidden()
                        TextField("Recognized text", text: $mapping.recognized)
                            .textFieldStyle(.roundedBorder)
                        Image(systemName: "arrow.right")
                            .foregroundStyle(.secondary)
                        TextField("Replacement", text: $mapping.replacement)
                            .textFieldStyle(.roundedBorder)
                        Button {
                            store.remove(id: mapping.id)
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                        .help("Delete replacement")
                    }
                }
                Button {
                    store.add()
                } label: {
                    Label("Add Replacement", systemImage: "plus")
                }
            } header: {
                Text("Hotword Replacements")
            } footer: {
                Text("Exact matches are replaced locally before adaptive correction. Longer phrases take priority, and replacements never make network requests.")
            }
        }
        .formStyle(.grouped)
    }
}
