import Foundation

extension SessionFlow {
    enum Kind {
        case down, up, both, fork, coming, fresh, waiting, busy, sleeping
    }

    func kind(coming: Bool = false) -> Kind? {
        if fork { return .fork }
        if live { return .waiting }
        if coming || onlyThere { return .coming }
        if busy && down == 0 { return .busy }
        if onlyHere { return .fresh }
        if down > 0 && up > 0 { return .both }
        if down > 0 { return .down }
        if up > 0 { return .up }
        return dormant ? .sleeping : nil
    }
}

extension SyncPreview {
    func flow(of row: SessionRow) -> SessionFlow {
        var flow = SessionFlow()
        for id in row.transcripts {
            guard let one = flows[id] else { continue }
            flow.up += one.up
            flow.down += one.down
            flow.fork = flow.fork || one.fork
            flow.live = flow.live || one.live
            flow.onlyHere = flow.onlyHere || one.onlyHere
            flow.onlyThere = flow.onlyThere || one.onlyThere
            flow.dormant = flow.dormant || one.dormant
            flow.busy = flow.busy || one.busy
            flow.folder = flow.folder || one.folder
        }
        return flow
    }
}

struct Forecast: Equatable {
    var down = 0
    var up = 0
    var forks = 0
    var folders = 0
    var busy = 0
    var waiting = 0
    var downBytes: Int64 = 0
    var upBytes: Int64 = 0

    var sessions: Int { down + up + forks }
    var isEmpty: Bool { sessions + folders == 0 }

    mutating func add(_ flow: SessionFlow, coming: Bool = false) {
        switch flow.kind(coming: coming) {
        case .down?, .coming?: down += 1
        case .up?, .fresh?: up += 1
        case .both?:
            down += 1
            up += 1
        case .fork?: forks += 1
        case .busy?:
            busy += 1
            return
        case .waiting?:
            waiting += 1
            return
        case .sleeping?, nil: return
        }
        downBytes += flow.down
        upBytes += flow.up
    }

    var pieces: [String] {
        var pieces: [String] = []
        if up > 0 { pieces.append(say("\(up) to push, \(Texts.size(upBytes))", "\(up) oturum gidecek, \(Texts.size(upBytes))")) }
        if down > 0 { pieces.append(say("\(down) to pull, \(Texts.size(downBytes))", "\(down) oturum inecek, \(Texts.size(downBytes))")) }
        if forks > 0 { pieces.append(say("\(forks) will fork", "\(forks) çatal oluşacak")) }
        if folders > 0 { pieces.append(say("\(Texts.many(folders, "missing folder", "missing folders")) to create", "\(folders) eksik klasör boş açılacak")) }
        return pieces
    }

    var facts: [StatusText.Fact] {
        var facts: [StatusText.Fact] = []
        if up > 0 { facts.append(.init(say("To push", "Gidecek"), "\(Texts.sessions(up)) · \(Texts.size(upBytes))")) }
        if down > 0 { facts.append(.init(say("To pull", "İnecek"), "\(Texts.sessions(down)) · \(Texts.size(downBytes))")) }
        if forks > 0 { facts.append(.init(say("Will fork", "Çatallanacak"), Texts.sessions(forks))) }
        if folders > 0 { facts.append(.init(say("Missing folders", "Eksik klasör"), say("\(folders) to create", "\(folders) klasör boş açılacak"))) }
        return facts + waits
    }

    var waits: [StatusText.Fact] {
        var facts: [StatusText.Fact] = []
        if busy > 0 {
            facts.append(.init(say("Running now", "Şu an çalışan"), say("\(Texts.sessions(busy)) · new messages are pushed when done", "\(busy) oturum · yeni mesajları bitince gidecek")))
        }
        if waiting > 0 {
            facts.append(.init(say("Open in Claude", "Claude'da açık"), say("\(Texts.sessions(waiting)) · pulled once closed", "\(waiting) oturum · kapanınca inecek")))
        }
        return facts
    }

    var aside: String? {
        var pieces: [String] = []
        if busy > 0 { pieces.append(say("\(Texts.sessions(busy)) running, new messages are pushed when done", "\(busy) oturum şu an çalışıyor, yeni mesajları bitince gidecek")) }
        if waiting > 0 { pieces.append(say("\(Texts.sessions(waiting)) open in Claude, pulled once closed", "\(waiting) oturum Claude'da açık, kapanınca inecek")) }
        return pieces.isEmpty ? nil : pieces.joined(separator: " · ")
    }
}

extension AppModel {
    var checking: Bool { previewing || remoteLook == .checking }

    var forecast: Forecast? {
        guard let preview else { return nil }
        var result = Forecast(folders: preview.folders.count)
        var seen = Set<String>()
        for row in rows {
            seen.formUnion(row.transcripts)
            result.add(preview.flow(of: row), coming: !row.coming.isEmpty && row.on.isEmpty && row.parked.isEmpty)
        }
        for (id, flow) in preview.flows where !seen.contains(id) { result.add(flow) }
        return result
    }
}
