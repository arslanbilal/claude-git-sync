import AppKit
import SwiftUI

struct SecondaryClick: NSViewRepresentable {
    var action: (CGPoint) -> Void

    func makeNSView(context: Context) -> ClickView {
        ClickView(action: action)
    }

    func updateNSView(_ view: ClickView, context: Context) {
        view.action = action
    }

    final class ClickView: NSView {
        var action: (CGPoint) -> Void

        init(action: @escaping (CGPoint) -> Void) {
            self.action = action
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) {
            nil
        }

        override func hitTest(_ point: NSPoint) -> NSView? {
            guard let event = NSApp.currentEvent else { return nil }
            let secondary = event.type == .rightMouseDown || (event.type == .leftMouseDown && event.modifierFlags.contains(.control))
            return secondary ? super.hitTest(point) : nil
        }

        override func rightMouseDown(with event: NSEvent) {
            report(event)
        }

        override func mouseDown(with event: NSEvent) {
            if event.modifierFlags.contains(.control) {
                report(event)
            } else {
                super.mouseDown(with: event)
            }
        }

        private func report(_ event: NSEvent) {
            guard let content = window?.contentView else { return }
            let point = content.convert(event.locationInWindow, from: nil)
            action(CGPoint(x: point.x, y: content.isFlipped ? point.y : content.bounds.height - point.y))
        }
    }
}

struct OutsideClick: NSViewRepresentable {
    var inside: [CGRect]
    var action: () -> Void

    func makeNSView(context: Context) -> Watcher {
        Watcher()
    }

    func updateNSView(_ view: Watcher, context: Context) {
        view.inside = inside
        view.action = action
    }

    static func dismantleNSView(_ view: Watcher, coordinator: ()) {
        view.stop()
    }

    final class Watcher: NSView {
        var inside: [CGRect] = []
        var action: () -> Void = {}
        private var monitor: Any?

        override func hitTest(_ point: NSPoint) -> NSView? {
            nil
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
                self?.look(event)
                return event
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        private func look(_ event: NSEvent) {
            guard let window, event.window === window, !event.modifierFlags.contains(.control), let content = window.contentView else { return }
            let spot = content.convert(event.locationInWindow, from: nil)
            let point = CGPoint(x: spot.x, y: content.isFlipped ? spot.y : content.bounds.height - spot.y)
            if !inside.contains(where: { $0.contains(point) }) { action() }
        }
    }
}
