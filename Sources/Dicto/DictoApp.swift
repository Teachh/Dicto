import AppKit
import KeyboardShortcuts
import SwiftUI

@main
struct DictoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var controller = AppController.shared

    var body: some Scene {
        MenuBarExtra {
            MenuContent(controller: controller)
        } label: {
            if let symbol = controller.menuBarSymbol {
                Image(systemName: symbol)
            } else if let logo = MenuBarIcon.image {
                Image(nsImage: logo)
            } else {
                Image(systemName: "mic")
            }
        }
        .menuBarExtraStyle(.menu)
    }
}

/// Custom menu-bar logo (derived from assets/icon.png by scripts/make_menubar_icon.swift).
/// A template image: macOS tints it for light/dark menu bars.
@MainActor
enum MenuBarIcon {
    static let image: NSImage? = {
        guard let url = resourceURL, let image = NSImage(contentsOf: url) else { return nil }
        image.size = NSSize(width: 18, height: 18)
        image.isTemplate = true
        return image
    }()

    /// In the packaged app, SwiftPM's `Bundle.module` looks in the .app root, which cannot be code-signed,
    /// so the resource bundle lives in Contents/Resources and is read from there. `Bundle.module` is only
    /// evaluated for `swift run`, where it resolves through the build directory.
    private static var resourceURL: URL? {
        if let bundleURL = Bundle.main.url(forResource: "Dicto_Dicto", withExtension: "bundle"),
           let url = Bundle(url: bundleURL)?.url(forResource: "MenuBarIcon", withExtension: "png") {
            return url
        }
        return Bundle.module.url(forResource: "MenuBarIcon", withExtension: "png")
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Menu-bar only (also set via LSUIElement in Info.plist for the packaged app).
        NSApp.setActivationPolicy(.accessory)
        AppController.shared.start()
    }
}

// MARK: - Menu

private struct MenuContent: View {
    @ObservedObject var controller: AppController

    var body: some View {
        Text(controller.statusLine)
        if let shortcut = KeyboardShortcuts.getShortcut(for: .toggleDictation) {
            Text("Shortcut: \(shortcut.description)")
        }

        Divider()

        if let last = controller.lastTranscription {
            Text("Last: " + Self.preview(last))
            Button("Copy again") { controller.copyLastTranscription() }
        } else {
            Text("No transcriptions yet")
        }

        Divider()

        Button("Settings…") { SettingsWindowController.shared.show(controller: controller) }
            .keyboardShortcut(",")
        Button("Quit Dicto") { NSApplication.shared.terminate(nil) }
            .keyboardShortcut("q")
    }

    private static func preview(_ text: String, limit: Int = 60) -> String {
        let singleLine = text.replacingOccurrences(of: "\n", with: " ")
        return singleLine.count > limit ? singleLine.prefix(limit) + "…" : singleLine
    }
}

// MARK: - Settings window

/// A plain AppKit window hosting the SwiftUI settings. Opening a `Settings` scene from a menu-bar-only
/// app is unreliable on macOS 14 (window opens behind other apps), so the window is managed explicitly.
@MainActor
final class SettingsWindowController {
    static let shared = SettingsWindowController()
    private var window: NSWindow?

    func show(controller: AppController) {
        if window == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(controller: controller)))
            window.title = "Dicto Settings"
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.isReleasedWhenClosed = false
            window.center()
            self.window = window
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}
