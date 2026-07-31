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
                        TextField("Correct hotword", text: $mapping.replacement)
                            .textFieldStyle(.roundedBorder)
                        Image(systemName: "arrow.left")
                            .foregroundStyle(.secondary)
                        TextField("Heard as (learned automatically)", text: $mapping.recognized)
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
                Text("Hotwords")
            } footer: {
                Text("Enter only the correct hotword if you do not know the misrecognition. The first time you fix it in the voice panel, “Heard as” is learned automatically. Exact local replacements take priority and never make network requests.")
            }
        }
        .formStyle(.grouped)
    }
}
