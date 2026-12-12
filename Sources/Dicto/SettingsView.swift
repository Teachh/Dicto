import AppKit
import AVFoundation
import KeyboardShortcuts
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    let controller: AppController

    var body: some View {
        TabView {
            GeneralSettingsView(permissions: controller.permissions)
                .tabItem { Label("General", systemImage: "gearshape") }
            VocabularySettingsView(store: controller.vocabulary)
                .tabItem { Label("Vocabulary", systemImage: "text.book.closed") }
        }
        .frame(width: 580, height: 460)
    }
}

// MARK: - General

private struct GeneralSettingsView: View {
    @ObservedObject var permissions: PermissionsModel
    @AppStorage(DictationLanguage.storageKey) private var languageRaw = DictationLanguage.auto.rawValue

    var body: some View {
        Form {
            Section("Global shortcut") {
                LabeledContent("Start / stop dictation:") {
                    ShortcutRecorder(name: .toggleDictation)
                }
            }

            Section {
                Picker("Language", selection: $languageRaw) {
                    ForEach(DictationLanguage.allCases) { Text($0.label).tag($0.rawValue) }
                }
            } header: {
                Text("Transcription")
            } footer: {
                Text("With Auto-detect, Whisper detects the language of each dictation. If you mix languages within one sentence, set your main language.")
            }

            Section("Permissions") {
                microphoneRow
                accessibilityRow
            }
        }
        .formStyle(.grouped)
        .onAppear { permissions.refresh() }
    }

    private var microphoneRow: PermissionRow {
        let undecided = permissions.microphone == .notDetermined
        return PermissionRow(
            title: "Microphone",
            detail: "Required to record your voice.",
            granted: permissions.microphone == .authorized,
            statusText: microphoneStatusText,
            requestTitle: undecided ? "Request access" : nil,
            request: permissions.requestMicrophone,
            openSettings: permissions.openMicrophoneSettings
        )
    }

    private var accessibilityRow: PermissionRow {
        let granted = permissions.accessibilityGranted
        return PermissionRow(
            title: "Accessibility",
            detail: "Required to paste the text with ⌘V into the active app.",
            granted: granted,
            statusText: granted ? "Granted" : "Not granted",
            requestTitle: granted ? nil : "Request access",
            request: permissions.promptAccessibility,
            openSettings: permissions.openAccessibilitySettings
        )
    }

    private var microphoneStatusText: String {
        switch permissions.microphone {
        case .authorized: "Granted"
        case .notDetermined: "Not determined"
        case .denied: "Denied"
        case .restricted: "Restricted"
        @unknown default: "Unknown"
        }
    }
}

private struct PermissionRow: View {
    let title: String
    let detail: String
    let granted: Bool
    let statusText: String
    /// Shown only when the permission can still be requested from inside the app.
    let requestTitle: String?
    let request: () -> Void
    let openSettings: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: granted ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(granted ? Color.green : Color.red)
                .font(.title3)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(title): \(statusText)").fontWeight(.medium)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if let requestTitle {
                Button(requestTitle, action: request)
            }
            Button("Open System Settings", action: openSettings)
        }
    }
}

// MARK: - Vocabulary

private struct EditTarget: Identifiable {
    let id = UUID()
    let entry: VocabularyEntry?
}

private struct VocabularySettingsView: View {
    @ObservedObject var store: VocabularyStore
    @State private var selection = Set<UUID>()
    @State private var editTarget: EditTarget?
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Proper nouns, acronyms or terms Whisper does not know. They guide the transcription and, if you define misheard variants, those are replaced by the exact term before pasting.")
                .font(.callout)
                .foregroundStyle(.secondary)

            if let warning = store.loadWarning {
                Text(warning).font(.caption).foregroundStyle(.orange)
            }

            List(selection: $selection) {
                ForEach(store.entries) { entry in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.term).font(.headline)
                        if !entry.aliases.isEmpty {
                            Text("Variants: " + entry.aliases.joined(separator: ", "))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .tag(entry.id)
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { editTarget = EditTarget(entry: entry) }
                }
            }
            .overlay {
                if store.entries.isEmpty {
                    ContentUnavailableView("No terms", systemImage: "text.book.closed",
                                           description: Text("Add the first one, for example “Efimer”."))
                }
            }
            .onDeleteCommand(perform: deleteSelection)

            HStack {
                Button("Add", systemImage: "plus") { editTarget = EditTarget(entry: nil) }
                Button("Edit", systemImage: "pencil") { editSelection() }
                    .disabled(selection.count != 1)
                Button("Delete", systemImage: "trash", action: deleteSelection)
                    .disabled(selection.isEmpty)
                Spacer()
                Button("Import…", action: importVocabulary)
                Button("Export…", action: exportVocabulary)
                    .disabled(store.entries.isEmpty)
            }
        }
        .padding()
        .sheet(item: $editTarget) { target in
            EntryEditor(entry: target.entry) { term, aliases in
                if let entry = target.entry {
                    try store.update(id: entry.id, term: term, aliases: aliases)
                } else {
                    try store.add(term: term, aliases: aliases)
                }
            }
        }
        .alert("Vocabulary", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message ?? "")
        }
    }

    private func editSelection() {
        guard selection.count == 1, let entry = store.entries.first(where: { selection.contains($0.id) }) else { return }
        editTarget = EditTarget(entry: entry)
    }

    private func deleteSelection() {
        guard !selection.isEmpty else { return }
        do {
            try store.remove(ids: selection)
            selection.removeAll()
        } catch {
            message = "Could not save the vocabulary: \(error.localizedDescription)"
        }
    }

    private func importVocabulary() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let changed = try store.importEntries(from: url)
            message = "Import complete: \(changed) entries added or updated."
        } catch {
            message = "Could not import: \(error.localizedDescription)"
        }
    }

    private func exportVocabulary() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "dicto-vocabulary.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try store.exportEntries(to: url)
        } catch {
            message = "Could not export: \(error.localizedDescription)"
        }
    }
}

private struct EntryEditor: View {
    let entry: VocabularyEntry?
    let onSave: (String, [String]) throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var term: String
    @State private var aliases: String
    @State private var errorText: String?

    init(entry: VocabularyEntry?, onSave: @escaping (String, [String]) throws -> Void) {
        self.entry = entry
        self.onSave = onSave
        _term = State(initialValue: entry?.term ?? "")
        _aliases = State(initialValue: entry?.aliases.joined(separator: ", ") ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(entry == nil ? "New term" : "Edit term").font(.headline)

            TextField("Exact term", text: $term, prompt: Text("Efimer"))
            TextField("Misheard variants (comma-separated)", text: $aliases,
                      prompt: Text("efímero, efimer"), axis: .vertical)
                .lineLimit(2...4)
            Text("Each variant is replaced by the term, respecting word boundaries and ignoring case.")
                .font(.caption)
                .foregroundStyle(.secondary)

            if let errorText {
                Text(errorText).font(.caption).foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save", action: save)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 420)
    }

    private func save() {
        do {
            try onSave(term, VocabularyEntry.parseAliases(aliases))
            dismiss()
        } catch {
            errorText = error.localizedDescription
        }
    }
}

// MARK: - Shortcut recorder

/// Own shortcut picker instead of `KeyboardShortcuts.Recorder`: the library's recorder loads localized strings
/// through SwiftPM's `Bundle.module`, which cannot be found inside a code-signed .app on other Macs.
/// Registering and persisting the shortcut still goes through the library.
private struct ShortcutRecorder: View {
    let name: KeyboardShortcuts.Name

    @State private var shortcut: KeyboardShortcuts.Shortcut?
    @State private var isRecording = false
    @State private var hint: String?
    @State private var monitor: Any?

    init(name: KeyboardShortcuts.Name) {
        self.name = name
        _shortcut = State(initialValue: KeyboardShortcuts.getShortcut(for: name))
    }

    var body: some View {
        HStack(spacing: 8) {
            Button(action: isRecording ? stopRecording : startRecording) {
                Text(label).frame(minWidth: 140)
            }
            Button("Reset") {
                KeyboardShortcuts.reset(name)
                shortcut = KeyboardShortcuts.getShortcut(for: name)
            }
            .disabled(isRecording)
        }
        .onDisappear { if isRecording { stopRecording() } }
    }

    private var label: String {
        if isRecording { return hint ?? "Press shortcut… (Esc to cancel)" }
        return shortcut?.description ?? "Record shortcut"
    }

    private func startRecording() {
        // Pause the current hotkey so pressing it here does not start a dictation.
        KeyboardShortcuts.disable(name)
        hint = nil
        isRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            handle(event)
            return nil // swallow every key while recording
        }
    }

    private func stopRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        isRecording = false
        hint = nil
        KeyboardShortcuts.enable(name) // no-op if already registered
    }

    private func handle(_ event: NSEvent) {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

        if modifiers.isEmpty {
            switch event.keyCode {
            case 53: // Escape
                stopRecording()
                return
            case 51, 117: // Delete / Forward delete: clear the shortcut
                KeyboardShortcuts.setShortcut(nil, for: name)
                shortcut = KeyboardShortcuts.getShortcut(for: name)
                stopRecording()
                return
            default:
                break
            }
        }

        // Without ⌘, ⌥ or ⌃ the shortcut would fire while typing normally.
        guard !modifiers.isDisjoint(with: [.command, .option, .control]),
              let newShortcut = KeyboardShortcuts.Shortcut(event: event) else {
            hint = "Hold ⌘, ⌥ or ⌃ and press a key"
            return
        }
        KeyboardShortcuts.setShortcut(newShortcut, for: name)
        shortcut = newShortcut
        stopRecording()
    }
}
