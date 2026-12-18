import DephxKit
import SwiftUI

/// Settings for the Preaching Assistant, reachable from both the app's main Settings and the
/// floating assistant card.
struct PreachingSettingsView: View {
    @Bindable var session: PreachingSession
    var showsDoneButton = false
    var onDone: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @State private var keyInput = ""
    @State private var savedPreview = KeychainSecretStore.maskedPreview
    @State private var editingKey = !KeychainSecretStore.hasKey
    @State private var feedbackMessage: String?

    var body: some View {
        Form {
            Section {
                if let savedPreview, !editingKey {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("OpenAI key saved")
                                .font(.subheadline.weight(.semibold))
                            Text(savedPreview)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Change") {
                            keyInput = ""
                            editingKey = true
                        }
                        Button("Remove", role: .destructive) {
                            KeychainSecretStore.delete()
                            self.savedPreview = nil
                            editingKey = true
                            session.pauseListening()
                            feedbackMessage = "Key removed from this iPad."
                        }
                    }
                } else {
                    SecureField("Paste your OpenAI key", text: $keyInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.body.monospaced())
                    HStack {
                        Button("Save Key") {
                            let trimmed = keyInput.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !trimmed.isEmpty else { return }
                            if KeychainSecretStore.save(trimmed) {
                                savedPreview = KeychainSecretStore.maskedPreview
                                keyInput = ""
                                editingKey = false
                                session.clearStatusNote()
                                feedbackMessage = "Key saved privately on this iPad."
                            } else {
                                feedbackMessage = "Could not save the key. Try again."
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(keyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                        if savedPreview != nil {
                            Button("Cancel") {
                                keyInput = ""
                                editingKey = false
                            }
                        }
                    }
                }
                if let feedbackMessage {
                    Text(feedbackMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("OpenAI Account")
            } footer: {
                Text("Your key stays encrypted on this iPad only and uses your own pay-as-you-go credit. Audio is never saved.")
            }

            Section {
                Toggle("Always show Prophetic Root", isOn: $session.includePropheticAngle)
                Toggle("Switch translation by voice", isOn: $session.voiceTranslationSwitch)
                Picker("Thinking mode", selection: $session.preset) {
                    ForEach(PreachingModelPreset.allCases) { option in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(option.label)
                            Text(option.detail).font(.caption).foregroundStyle(.secondary)
                        }
                        .tag(option)
                    }
                }
                .pickerStyle(.inline)
            } header: {
                Text("While Preaching")
            } footer: {
                Text("When voice switching is on, saying 'read that in AMPC' or 'show NIV' opens that translation on BibleGateway for the verse on screen.")
            }

            Section {
                LabeledContent("Offline Bible", value: "King James Version (KJV)")
            } header: {
                Text("Translations")
            } footer: {
                Text("KJV is built into the app for instant verified verses. Tap the KJV button on any verse to search and open AMPC, NIV, TPT, and other translations on BibleGateway.")
            }
        }
        .navigationTitle("Preaching Assistant")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if showsDoneButton {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                        onDone?()
                    }
                }
            }
        }
    }
}
