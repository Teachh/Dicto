import AppKit
import SwiftUI

/// Non-activating, click-through panel: never steals focus from the app the user is dictating into.
private final class HUDPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class FloatingHUD {
    private static let size = NSSize(width: 340, height: 68)
    private let panel: NSPanel

    init(controller: AppController) {
        panel = HUDPanel(
            contentRect: NSRect(origin: .zero, size: Self.size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false // the SwiftUI view draws its own
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.contentView = NSHostingView(rootView: HUDView(controller: controller))
    }

    func show() {
        panel.setFrame(frame(on: screenForPointer()), display: false)
        panel.orderFrontRegardless()
    }

    func hide() {
        panel.orderOut(nil)
    }

    /// Bottom-center of the screen the pointer is on.
    private func frame(on screen: NSScreen?) -> NSRect {
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 800, height: 600)
        return NSRect(
            x: visible.midX - Self.size.width / 2,
            y: visible.minY + 72,
            width: Self.size.width,
            height: Self.size.height
        )
    }

    private func screenForPointer() -> NSScreen? {
        let pointer = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) } ?? NSScreen.main
    }
}

// MARK: - View

struct HUDView: View {
    @ObservedObject var controller: AppController

    var body: some View {
        HStack(spacing: 12) {
            leading
            Text(message)
                .font(.system(size: 13, weight: .medium))
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .frame(minWidth: 180, maxWidth: 320)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(0.12)))
        .shadow(color: .black.opacity(0.25), radius: 10, y: 3)
        .frame(width: 340, height: 68)
    }

    @ViewBuilder private var leading: some View {
        switch controller.state {
        case .recording:
            LevelBars(level: controller.audioLevel)
        case .transcribing:
            ProgressView().controlSize(.small)
        case .error:
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        case .downloadingModel, .idle:
            Image(systemName: "info.circle").foregroundStyle(.secondary)
        }
    }

    private var message: String {
        switch controller.state {
        case .recording: "Listening…"
        case .transcribing: "Transcribing…"
        case .error(let message): message
        case .downloadingModel, .idle: controller.notice ?? controller.statusLine
        }
    }
}

private struct LevelBars: View {
    let level: Float
    private let weights: [CGFloat] = [0.5, 0.8, 1.0, 0.8, 0.5]

    var body: some View {
        HStack(spacing: 3) {
            Circle().fill(.red).frame(width: 8, height: 8).padding(.trailing, 4)
            ForEach(weights.indices, id: \.self) { index in
                Capsule()
                    .fill(.primary.opacity(0.8))
                    .frame(width: 3, height: 4 + 18 * CGFloat(level) * weights[index])
            }
        }
        .frame(height: 24)
        .animation(.easeOut(duration: 0.08), value: level)
    }
}
