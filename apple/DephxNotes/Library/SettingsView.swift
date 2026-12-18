import DephxKit
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var paper = Preferences.defaultPaper
    @State private var confirmChange = false
    @AppStorage(Preferences.themeKey) private var theme = AppTheme.standard

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Paper", selection: Binding(
                        get: { PaperChoice(paper) },
                        set: { paper = $0.config; Preferences.setDefaultPaper($0.config) })) {
                        ForEach(PaperChoice.all) { choice in
                            Text(choice.label).tag(choice)
                        }
                    }
                } header: {
                    Text("New notes")
                } footer: {
                    Text("Each note keeps its own paper. You can change it on the page with Lines & Grids.")
                }
                Section {
                    Picker("Color", selection: $theme) {
                        ForEach(AppTheme.allCases) { option in
                            Label {
                                Text(option.name)
                            } icon: {
                                Circle().fill(option.accent).frame(width: 22, height: 22)
                            }
                            .tag(option)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } header: {
                    Text("Color")
                } footer: {
                    Text("Changes the color of buttons, folders and selections. Your notes and paper stay as they are.")
                }
                Section {
                    NavigationLink {
                        PreachingSettingsView(session: model.preaching)
                    } label: {
                        LabeledContent("Preaching Assistant", value: KeychainSecretStore.hasKey ? "Ready" : "Set up")
                    }
                } header: {
                    Text("Preaching")
                } footer: {
                    Text("Listens live on demand while you preach to suggest verified Scripture and prophetic context. Audio is never saved.")
                }
                Section {
                    LabeledContent("Notes folder", value: model.vaultName)
                    Button("Choose a Different Folder") { confirmChange = true }
                } footer: {
                    Text("Your notes are regular files in this folder. Choosing a different folder does not move or delete them.")
                }
                AboutSection()
            }
            // Menu pickers keep the colour they were built with; rebuild the form so every value
            // takes the new color at once.
            .id(theme)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .alert("Choose a different folder?", isPresented: $confirmChange) {
                Button("Cancel", role: .cancel) {}
                Button("Choose Folder") {
                    dismiss()
                    model.changeFolder()
                }
            } message: {
                Text("Notes in \(model.vaultName) stay where they are. You can pick that folder again any time.")
            }
        }
    }
}

/// The ten Lines & Grids choices, in the order the picker shows them.
struct PaperChoice: Hashable, Identifiable {
    let style: PaperStyle
    let density: PaperDensity

    init(style: PaperStyle, density: PaperDensity) {
        self.style = style
        self.density = style == .blank ? .medium : density
    }

    init(_ paper: PaperConfig) { self.init(style: paper.style, density: paper.density) }

    var id: String { "\(style.rawValue)-\(density.rawValue)" }
    var config: PaperConfig { PaperConfig(style: style, density: density) }

    var label: String {
        switch style {
        case .blank: return "Blank"
        case .lined: return "Lines, \(densityName(small: false))"
        case .grid: return "Grid, \(densityName(small: true))"
        case .dotted: return "Dots, \(densityName(small: true))"
        }
    }

    private func densityName(small: Bool) -> String {
        switch density {
        case .narrow: return small ? "Small" : "Narrow"
        case .medium: return "Medium"
        case .wide: return small ? "Large" : "Wide"
        }
    }

    static let all: [PaperChoice] = [PaperChoice(style: .blank, density: .medium)]
        + [PaperStyle.lined, .grid, .dotted].flatMap { style in
            PaperDensity.allCases.map { PaperChoice(style: style, density: $0) }
        }
}
