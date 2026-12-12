import AppKit
import ApplicationServices

/// Pastes text into whatever app has focus: swap the pasteboard, press ⌘V, restore the pasteboard.
@MainActor
enum PasteService {
    enum PasteError: LocalizedError {
        case accessibilityDenied
        case eventCreationFailed

        var errorDescription: String? {
            switch self {
            case .accessibilityDenied:
                "Text copied to the clipboard, but the Accessibility permission is missing to paste it automatically."
            case .eventCreationFailed:
                "Could not simulate ⌘V. The text remains on the clipboard."
            }
        }
    }

    /// Time the target app gets to read the pasteboard before we restore the previous contents.
    static let restoreDelay: Duration = .milliseconds(150)

    /// Convention (nspasteboard.org) so clipboard managers skip this temporary entry.
    private static let transientType = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
    private static let virtualKeyV: CGKeyCode = 0x09

    private typealias Snapshot = [[NSPasteboard.PasteboardType: Data]]

    static func paste(_ text: String) async throws {
        let pasteboard = NSPasteboard.general

        guard AXIsProcessTrusted() else {
            // Cannot press ⌘V: leave the text on the clipboard so the user can paste it manually.
            write(text, to: pasteboard, transient: false)
            throw PasteError.accessibilityDenied
        }

        let saved = snapshot(of: pasteboard)
        write(text, to: pasteboard, transient: true)
        let ourChangeCount = pasteboard.changeCount

        do {
            try postCommandV()
        } catch {
            // Keep the text available; do not restore.
            throw error
        }

        try? await Task.sleep(for: restoreDelay)

        // If something else wrote to the pasteboard meanwhile (user copied, another app…), leave it alone.
        if pasteboard.changeCount == ourChangeCount {
            restore(saved, to: pasteboard)
        }
    }

    /// Copies text to the pasteboard without pasting (used by "copy last transcription").
    static func copy(_ text: String) {
        write(text, to: .general, transient: false)
    }

    // MARK: - Pasteboard

    private static func write(_ text: String, to pasteboard: NSPasteboard, transient: Bool) {
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        if transient { item.setData(Data(), forType: transientType) }
        pasteboard.clearContents()
        pasteboard.writeObjects([item])
    }

    private static func snapshot(of pasteboard: NSPasteboard) -> Snapshot {
        (pasteboard.pasteboardItems ?? []).map { item in
            var contents: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types {
                if let data = item.data(forType: type) { contents[type] = data }
            }
            return contents
        }
    }

    private static func restore(_ snapshot: Snapshot, to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        let items = snapshot.map { contents -> NSPasteboardItem in
            let item = NSPasteboardItem()
            for (type, data) in contents { item.setData(data, forType: type) }
            return item
        }
        if !items.isEmpty { pasteboard.writeObjects(items) }
    }

    // MARK: - Key event

    private static func postCommandV() throws {
        guard
            let source = CGEventSource(stateID: .combinedSessionState),
            let keyDown = CGEvent(keyboardEventSource: source, virtualKey: virtualKeyV, keyDown: true),
            let keyUp = CGEvent(keyboardEventSource: source, virtualKey: virtualKeyV, keyDown: false)
        else { throw PasteError.eventCreationFailed }

        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        keyDown.post(tap: .cgSessionEventTap)
        keyUp.post(tap: .cgSessionEventTap)
    }
}
