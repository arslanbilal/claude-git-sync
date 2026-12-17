import AppKit
import SwiftUI

struct WindowSizer: NSViewRepresentable {
    let size: NSSize

    func makeNSView(context: Context) -> NSView {
        SizerView(size: size)
    }

    func updateNSView(_ view: NSView, context: Context) {}
}

final class SizerView: NSView {
    private let size: NSSize
    private var applied = false
    private var watchers: [NSObjectProtocol] = []

    init(size: NSSize) {
        self.size = size
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) {
        nil
    }

    deinit {
        watchers.forEach(NotificationCenter.default.removeObserver)
    }

    private func raiseBar(_ window: NSWindow) {
        let bar = NSToolbar(identifier: "top")
        bar.allowsUserCustomization = false
        window.toolbar = bar
        window.toolbarStyle = .unified
        window.titlebarSeparatorStyle = .none
    }

    private func apply(to window: NSWindow) {
        let frame = window.frame
        var target = size
        let screen = (window.screen ?? NSScreen.main)?.visibleFrame
        if let screen {
            target.width = min(target.width, screen.width - 40)
            target.height = min(target.height, screen.height - 40)
        }
        var origin = NSPoint(x: frame.midX - target.width / 2, y: frame.maxY - target.height)
        if let screen {
            origin.x = min(max(origin.x, screen.minX + 20), screen.maxX - target.width - 20)
            origin.y = min(max(origin.y, screen.minY + 20), screen.maxY - target.height - 20)
        }
        window.setFrame(NSRect(origin: origin, size: target), display: true)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window, !applied else { return }
        applied = true
        raiseBar(window)
        let center = NotificationCenter.default
        watchers = [
            center.addObserver(forName: NSWindow.willEnterFullScreenNotification, object: window, queue: .main) { [weak window] _ in window?.toolbar = nil },
            center.addObserver(forName: NSWindow.didExitFullScreenNotification, object: window, queue: .main) { [weak self, weak window] _ in
                if let window { self?.raiseBar(window) }
            },
        ]
        apply(to: window)
        DispatchQueue.main.async { self.apply(to: window) }
    }
}
