import AppKit
import ApplicationServices
import AVFoundation

/// Microphone and Accessibility state, plus deep links to the System Settings panes.
@MainActor
final class PermissionsModel: ObservableObject {
    @Published private(set) var microphone: AVAuthorizationStatus
    @Published private(set) var accessibilityGranted: Bool

    nonisolated static var isAccessibilityTrusted: Bool { AXIsProcessTrusted() }

    init() {
        microphone = AVCaptureDevice.authorizationStatus(for: .audio)
        accessibilityGranted = AXIsProcessTrusted()
        // Re-check when coming back from System Settings.
        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.refresh() }
        }
    }

    func refresh() {
        microphone = AVCaptureDevice.authorizationStatus(for: .audio)
        accessibilityGranted = AXIsProcessTrusted()
    }

    /// Returns true if recording is allowed, asking the system prompt first if the user has not decided yet.
    func ensureMicrophoneAccess() async -> Bool {
        if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
            _ = await AVCaptureDevice.requestAccess(for: .audio)
        }
        refresh()
        return microphone == .authorized
    }

    func requestMicrophone() {
        Task { _ = await ensureMicrophoneAccess() }
    }

    /// Shows the system Accessibility prompt (which links to System Settings).
    func promptAccessibility() {
        // "AXTrustedCheckOptionPrompt" is the value of kAXTrustedCheckOptionPrompt.
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        refresh()
    }

    func openMicrophoneSettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")
    }

    func openAccessibilitySettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
    }

    private func open(_ url: String) {
        if let url = URL(string: url) { NSWorkspace.shared.open(url) }
    }
}
