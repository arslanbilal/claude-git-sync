import AppKit
import SwiftUI

final class Stage: NSWindow {
    static let hidden = NSPoint(x: -30000, y: -30000)

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        super.setFrame(NSRect(origin: Stage.hidden, size: frameRect.size), display: flag)
    }
}

@main
enum Driver {
    static var steps: [[Any]] = []
    static var out = ""
    static var log: [String] = []
    static var stage: Stage!
    static var menu: Stage!
    static var model: AppModel!

    static func shot(_ window: NSWindow, _ name: String) {
        guard let view = window.contentView else { return }
        view.layoutSubtreeIfNeeded()
        let size = view.bounds.size
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2, bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        rep.size = size
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(out)/\(name).png"))
    }

    static func mouse(_ window: NSWindow, _ type: NSEvent.EventType, _ x: Double, _ y: Double, flags: NSEvent.ModifierFlags = [], clicks: Int = 1) {
        let point = NSPoint(x: x, y: Double(window.frame.height) - y)
        if let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                          windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: type == .leftMouseUp || type == .rightMouseUp ? 0 : 1) {
            NSApp.postEvent(event, atStart: false)
        }
    }

    static func key(_ window: NSWindow, _ code: UInt16, _ text: String, _ flags: NSEvent.ModifierFlags, equivalent: Bool = false) {
        for down in [true, false] {
            guard let event = NSEvent.keyEvent(with: down ? .keyDown : .keyUp, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                               context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code) else { continue }
            if equivalent {
                if down { log.append("kısayol \(text.debugDescription) \(flags.rawValue): \(window.performKeyEquivalent(with: event))") }
            } else {
                window.sendEvent(event)
            }
        }
    }

    static func number(_ value: Any) -> Double { (value as? NSNumber)?.doubleValue ?? 0 }

    static func run(_ index: Int) {
        guard index < steps.count else {
            try? log.joined(separator: "\n").write(toFile: "\(out)/log.txt", atomically: true, encoding: .utf8)
            exit(0)
        }
        let step = steps[index]
        var pause = 0.35
        let name = step.first as? String ?? ""
        switch name {
        case "wait": pause = number(step[1])
        case "shot": shot(stage, step[1] as? String ?? "x")
        case "shotsheet":
            if let sheet = stage.attachedSheet { shot(sheet, step[1] as? String ?? "sheet") } else { log.append("sayfa yok") }
        case "shotmenu":
            menu.setContentSize(menu.contentView?.fittingSize ?? NSSize(width: 360, height: 300))
            shot(menu, step[1] as? String ?? "menu")
        case "size": stage.setFrame(NSRect(x: 0, y: 0, width: number(step[1]), height: number(step[2])), display: true)
        case "tclick":
            for count in 1...3 {
                mouse(stage, .leftMouseDown, number(step[1]), number(step[2]), clicks: count)
                mouse(stage, .leftMouseUp, number(step[1]), number(step[2]), clicks: count)
            }
        case "click", "cmdclick", "shiftclick", "dclick", "rclick":
            let flags: NSEvent.ModifierFlags = name == "cmdclick" ? .command : name == "shiftclick" ? .shift : []
            let (x, y) = (number(step[1]), number(step[2]))
            if name == "rclick" {
                mouse(stage, .rightMouseDown, x, y)
                mouse(stage, .rightMouseUp, x, y)
            } else {
                mouse(stage, .leftMouseDown, x, y, flags: flags)
                mouse(stage, .leftMouseUp, x, y, flags: flags)
                if name == "dclick" {
                    mouse(stage, .leftMouseDown, x, y, clicks: 2)
                    mouse(stage, .leftMouseUp, x, y, clicks: 2)
                }
            }
        case "mclick":
            mouse(menu, .leftMouseDown, number(step[1]), number(step[2]))
            mouse(menu, .leftMouseUp, number(step[1]), number(step[2]))
        case "drag":
            let (x1, y1, x2, y2) = (number(step[1]), number(step[2]), number(step[3]), number(step[4]))
            mouse(stage, .leftMouseDown, x1, y1)
            for part in 1...8 {
                let share = Double(part) / 8
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.04 * Double(part)) { mouse(stage, .leftMouseDragged, x1 + (x2 - x1) * share, y1 + (y2 - y1) * share) }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { mouse(stage, .leftMouseUp, x2, y2) }
            pause = 0.9
        case "type":
            for character in (step[1] as? String ?? "") { key(stage, 0, String(character), []) }
        case "key":
            key(stage, UInt16(number(step[1])), step.count > 3 ? step[3] as? String ?? "" : "", (step.count > 2 ? step[2] as? String ?? "" : "").contains("cmd") ? .command : [])
        case "equiv":
            key(stage, UInt16(number(step[1])), step.count > 3 ? step[3] as? String ?? "" : "", (step.count > 2 ? step[2] as? String ?? "" : "").contains("cmd") ? .command : [], equivalent: true)
        case "hit":
            if let frame = stage.contentView?.superview {
                let hit = frame.hitTest(NSPoint(x: number(step[1]), y: Double(stage.frame.height) - number(step[2])))
                log.append("vuruş \(step[1]),\(step[2]): \(hit.map { String(describing: type(of: $0)).prefix(50) } ?? "yok")")
            }
        case "guard":
            let risky = model.pending.contains { !$0.value && model.holds($0.key.account) } || !model.pendingArchive.isEmpty || model.pending.isEmpty
            log.append("uygula güvenli mi: \(!risky) (bekleyen \(model.pending.count), açık hesap \(model.heldAccount ?? "-"))")
            if risky {
                try? log.joined(separator: "\n").write(toFile: "\(out)/log.txt", atomically: true, encoding: .utf8)
                exit(0)
            }
        case "state":
            log.append("durum: yeniden=\(model.appearsAfterRestart) gelen=\(model.arrived) sayfa-seçili=\(model.openedSession ?? "-") bekleyen=\(model.pending.count) arşiv=\(model.pendingArchive.count) sıralama=\(model.sessionSort.rawValue)/\(model.sessionAscending) grup=\(model.sessionGrouping.rawValue) kapsam=\(model.sessionScope.rawValue) raf=\(model.sessionShelf.rawValue) arama='\(model.sessionSearch)' gizli-sütun=\(model.hiddenColumns.sorted()) genişlik=\(model.columnWidths.mapValues { Int($0) }.sorted { $0.key < $1.key }) süzgeç=\(model.sessionFilter.count)+\(model.sessionFilter.accounts.count) dil=\(model.language.rawValue) tema=\(model.theme.rawValue) satır=\(model.rows.count) meşgul=\(model.busy ?? "-") eşitleniyor=\(model.isSyncing) kontrol=\(model.checking) önizleme=\(model.preview != nil) sorun=\(model.assignProblem ?? "-") hata=\(model.failure ?? "-")")
        case "repo":
            log.append("repo: bağlı=\(model.settings.shown) durum=\(model.repository.map { "\($0)" } ?? "-") meşgul=\(model.busy ?? "-") bekleyen değişiklik=\(model.pendingChange.map { "\(Settings(remote: $0.name).shown) bizim=\($0.ours)" } ?? "-") sorun=\(model.setupProblem ?? "-") hata=\(model.failure ?? "-") son eşitleme=\(model.report?.uploadedFiles ?? -1) dosya")
        case "open": model.openedSession = model.rows.first { $0.title == (step[1] as? String ?? "") }?.id
        case "sync": model.sync()
        case "notice": model.notice = step[1] as? String
        case "stop": model.stopSync()
        case "accept":
            if let change = model.pendingChange {
                model.pendingChange = nil
                model.setUpRepository(change.name)
            } else {
                log.append("onaylanacak değişiklik yok")
            }
        case "shotchange":
            if let change = model.pendingChange {
                let card = Stage(contentRect: NSRect(origin: Stage.hidden, size: NSSize(width: 480, height: 300)), styleMask: [.borderless], backing: .buffered, defer: false)
                card.contentView = NSHostingView(rootView: RepositoryChangeSheet(model: model, change: change))
                card.setContentSize(card.contentView?.fittingSize ?? NSSize(width: 480, height: 300))
                card.orderFrontRegardless()
                shot(card, step[1] as? String ?? "degisiklik")
                card.orderOut(nil)
            } else {
                log.append("gösterilecek değişiklik yok")
            }
        case "info":
            log.append("pencere \(stage.frame.size) güvenli \(stage.contentView?.safeAreaInsets.top ?? -1) araç çubuğu \(stage.toolbar != nil) görünüm \(NSApp.effectiveAppearance.name.rawValue)")
        default: log.append("bilinmeyen adım: \(name)")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + pause) { run(index + 1) }
    }

    static func main() {
        signal(SIGPIPE, SIG_IGN)
        let environment = ProcessInfo.processInfo.environment
        out = environment["CGS_OUT"] ?? "."
        if let path = environment["CGS_STEPS"], let data = FileManager.default.contents(atPath: path), let list = try? JSONSerialization.jsonObject(with: data) as? [[Any]] { steps = list }
        if let language = environment["CGS_LANG"].flatMap(Language.init(rawValue:)) { Language.current = language }
        if environment["CGS_KEEP"] == nil, let domain = Bundle.main.bundleIdentifier { UserDefaults.standard.removePersistentDomain(forName: domain) }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        (Theme(rawValue: environment["CGS_THEME"] ?? "") ?? .light).apply()
        model = environment["CGS_DEMO"].map(AppModel.sample) ?? AppModel()
        if environment["CGS_DEMO"] == nil, let theme = Theme(rawValue: environment["CGS_THEME"] ?? "") { model.isSample = true; model.theme = theme; model.isSample = false }
        let page = environment["CGS_PAGE"].flatMap(Page.init(rawValue:)) ?? .sessions
        stage = Stage(contentRect: NSRect(origin: Stage.hidden, size: SyncApp.windowSize), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        stage.titlebarAppearsTransparent = true
        stage.titleVisibility = .hidden
        stage.title = "Claude Git Sync"
        stage.contentView = NSHostingView(rootView: MainWindow(model: model, start: page))
        stage.orderFrontRegardless()
        stage.makeKey()
        menu = Stage(contentRect: NSRect(origin: Stage.hidden, size: NSSize(width: 360, height: 400)), styleMask: [.borderless], backing: .buffered, defer: false)
        menu.contentView = NSHostingView(rootView: MenuView(model: model))
        menu.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now() + (Double(environment["CGS_START"] ?? "") ?? 2.0)) { run(0) }
        app.run()
    }
}
