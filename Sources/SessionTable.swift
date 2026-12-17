import Foundation

enum SessionGrouping: String, CaseIterable, Identifiable {
    case none, folder, originAccount, originHost, lastHost, month

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return say("None", "Yok")
        case .folder: return say("Folder", "Klasör")
        case .originAccount: return say("Origin account", "İlk hesap")
        case .originHost: return say("Origin Mac", "İlk Mac")
        case .lastHost: return say("Last used on", "Son devam eden Mac")
        case .month: return say("Month", "Ay")
        }
    }
}

enum SessionShelf: String, CaseIterable, Identifiable {
    case all, active, archived, deleted

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return say("All", "Tümü")
        case .active: return say("Active", "Aktif")
        case .archived: return say("Archived", "Arşivlenen")
        case .deleted: return say("Deleted", "Silinen")
        }
    }

    var icon: String {
        switch self {
        case .all: return "square.stack"
        case .active: return "tray"
        case .archived: return "archivebox"
        case .deleted: return "trash"
        }
    }

    var help: String {
        switch self {
        case .all: return say("Every session: active, archived and deleted. A yellow box at the start of a row means archived, a red bin means deleted.",
                              "Aktif, arşivlenen ve silinen bütün oturumlar; satırın başındaki sarı kutu arşivlenen, kırmızı çöp silinen demektir")
        case .active: return say("Sessions that aren't archived and are in at least one account. Sessions deleted from only some accounts are here too, with those accounts unchecked.",
                                 "Arşivlenmemiş ve en az bir hesapta açık oturumlar; bazı hesaplardan silinmiş olanlar da burada, o hesapların kutusu boştur")
        case .archived: return say("Sessions archived in Claude. Archiving is shared by all accounts; the latest archive or unarchive wins.",
                                   "Claude'da arşivlenmiş oturumlar; arşiv bütün hesaplarda ortaktır, en son yapılan arşivleme ya da geri alma geçerlidir")
        case .deleted: return say("Sessions removed from every account. The conversation itself isn't deleted; check an account to bring it back.",
                                  "Bütün hesaplarda kapalı, yani her hesaptan silinmiş oturumlar; konuşma silinmez, bir hesabın kutusunu işaretleyince geri gelir")
        }
    }

    static func of(_ row: SessionRow, accounts: Set<String>) -> SessionShelf {
        gone(row, accounts: accounts) ? .deleted : row.archived ? .archived : .active
    }

    static func gone(_ row: SessionRow, accounts: Set<String>) -> Bool {
        row.on.isEmpty && (!row.parked.isDisjoint(with: accounts) || (row.hiddenCopy && row.coming.isEmpty))
    }

    func contains(_ row: SessionRow, accounts: Set<String>) -> Bool {
        let gone = SessionShelf.gone(row, accounts: accounts)
        switch self {
        case .all: return true
        case .active: return !row.archived && !gone
        case .archived: return row.archived && !gone
        case .deleted: return gone
        }
    }
}

enum SessionRemoval: String, CaseIterable, Identifiable {
    case everywhere, somewhere, nowhere

    var id: String { rawValue }

    var title: String {
        switch self {
        case .everywhere: return say("Deleted from all accounts", "Her hesaptan silinmiş")
        case .somewhere: return say("Deleted from some accounts", "Bazı hesaplardan silinmiş")
        case .nowhere: return say("Never deleted", "Hiç silinmemiş")
        }
    }

    func matches(_ row: SessionRow, accounts: Set<String>) -> Bool {
        let removed = !row.parked.isDisjoint(with: accounts)
        switch self {
        case .everywhere: return SessionShelf.gone(row, accounts: accounts)
        case .somewhere: return removed && !row.on.isEmpty
        case .nowhere: return !removed && !SessionShelf.gone(row, accounts: accounts)
        }
    }
}

enum SessionSort: String, CaseIterable, Identifiable {
    case activity, created, size, turns, title, folder, origin

    var id: String { rawValue }

    var title: String {
        switch self {
        case .activity: return say("Last active", "Son etkinlik")
        case .created: return say("Created", "İlk açılış")
        case .size: return say("Size", "Boyut")
        case .turns: return say("Messages", "Mesaj sayısı")
        case .title: return say("Name", "Ad")
        case .folder: return say("Folder", "Klasör")
        case .origin: return say("Origin account", "İlk hesap")
        }
    }

    var startsAscending: Bool { self == .title || self == .folder || self == .origin }

    func direction(_ ascending: Bool) -> String {
        switch self {
        case .activity, .created: return ascending ? say("Oldest first", "Eskiden yeniye") : say("Newest first", "Yeniden eskiye")
        case .size, .turns: return ascending ? say("Smallest first", "Küçükten büyüğe") : say("Largest first", "Büyükten küçüğe")
        case .title, .folder, .origin: return ascending ? say("A to Z", "A'dan Z'ye") : say("Z to A", "Z'den A'ya")
        }
    }
}

enum SessionColumn: String, CaseIterable, Identifiable {
    case origin, turns, size, day

    var id: String { rawValue }

    var title: String {
        switch self {
        case .origin: return say("Origin", "İlk hesap")
        case .turns: return say("Messages", "Mesaj")
        case .size: return say("Size", "Boyut")
        case .day: return say("Last active", "Son etkinlik")
        }
    }

    var sort: SessionSort {
        switch self {
        case .origin: return .origin
        case .size: return .size
        case .turns: return .turns
        case .day: return .activity
        }
    }
}

enum SessionPeriod: String, CaseIterable, Identifiable {
    case today, week, month, older

    var id: String { rawValue }

    var title: String {
        switch self {
        case .today: return say("Today", "Bugün")
        case .week: return say("Last 7 days", "Son 7 gün")
        case .month: return say("Last 30 days", "Son 30 gün")
        case .older: return say("Older", "Daha eski")
        }
    }

    func contains(_ milliseconds: Int64, now: Date) -> Bool {
        let date = Date(timeIntervalSince1970: Double(milliseconds) / 1000)
        let age = now.timeIntervalSince(date)
        switch self {
        case .today: return Calendar.current.isDate(date, inSameDayAs: now)
        case .week: return age <= 7 * 86_400
        case .month: return age <= 30 * 86_400
        case .older: return age > 30 * 86_400
        }
    }
}

enum SessionFlag: String, CaseIterable, Identifiable {
    case inParent, hidden, folderMissing, forks, large

    var id: String { rawValue }

    var title: String {
        switch self {
        case .inParent: return say("Duplicate of its parent", "Tamamı üst oturumunda olan")
        case .hidden: return say("Not in any account", "Hiçbir hesapta açık değil")
        case .folderMissing: return say("Folder missing on this Mac", "Klasörü bu Mac'te yok")
        case .forks: return say("Forks", "Çatallar")
        case .large: return say("Larger than 100 MB", "100 MB'tan büyük")
        }
    }

    func matches(_ row: SessionRow) -> Bool {
        switch self {
        case .inParent: return row.inParent
        case .hidden: return row.on.isEmpty
        case .folderMissing: return row.folderMissing
        case .forks: return row.fork
        case .large: return (row.size ?? 0) > 100_000_000
        }
    }
}

enum SessionPresence: String, CaseIterable, Identifiable {
    case on, off, all

    var id: String { rawValue }

    var title: String {
        switch self {
        case .on: return say("In this account", "Bu hesapta açık olanlar")
        case .off: return say("Not in this account", "Bu hesapta kapalı olanlar")
        case .all: return say("All, highlight column", "Tümü, sütun vurgulu")
        }
    }

    func matches(_ row: SessionRow, _ account: String) -> Bool {
        switch self {
        case .on: return row.on.contains(account)
        case .off: return !row.on.contains(account)
        case .all: return true
        }
    }
}

struct SessionFilter: Equatable {
    var accounts: [String: SessionPresence] = [:]
    var originAccounts: Set<String> = []
    var originHosts: Set<String> = []
    var lastHosts: Set<String> = []
    var periods: Set<SessionPeriod> = []
    var pins: Set<Bool> = []
    var archive: Set<Bool> = []
    var deleted: Set<SessionRemoval> = []
    var flags: Set<SessionFlag> = []

    var count: Int { originAccounts.count + originHosts.count + lastHosts.count + periods.count + pins.count + archive.count + deleted.count + flags.count }
    var isEmpty: Bool { count == 0 && !accounts.values.contains { $0 != .all } }

    func passes(_ row: SessionRow, now: Date, accounts: Set<String>) -> Bool {
        if !self.accounts.allSatisfy({ $0.value.matches(row, $0.key) }) { return false }
        if !originAccounts.isEmpty && !originAccounts.contains(row.originAccount.flatMap { accounts.contains($0) ? $0 : nil } ?? "") { return false }
        if !originHosts.isEmpty && !originHosts.contains(row.originHost ?? "") { return false }
        if !lastHosts.isEmpty && !lastHosts.contains(row.host ?? "") { return false }
        if !periods.isEmpty && !periods.contains(where: { $0.contains(row.lastActivity, now: now) }) { return false }
        if !pins.isEmpty && !pins.contains(row.pinned) { return false }
        if !archive.isEmpty && !archive.contains(row.archived) { return false }
        if !deleted.isEmpty && !deleted.contains(where: { $0.matches(row, accounts: accounts) }) { return false }
        return flags.allSatisfy { $0.matches(row) }
    }
}

enum SessionSizes {
    static func measure(_ paths: AppPaths) -> [String: Int64] {
        let layout = Layout(paths: paths)
        var sizes: [String: Int64] = [:]
        var folders = FileOps.names(in: paths.projects).map { paths.projects.appendingPathComponent($0, isDirectory: true) }
        folders.append(paths.fileHistory)
        var counted = Set<String>()
        for folder in folders where counted.insert(folder.resolvingSymlinksInPath().standardizedFileURL.path).inserted {
            for name in FileOps.names(in: folder) where Layout.startsWithSessionID(name) {
                let url = folder.appendingPathComponent(name)
                let real = layout.follow(url) ?? layout.follow(url, directory: true) ?? url
                sizes[String(name.prefix(36)), default: 0] += total(real)
            }
        }
        return sizes
    }

    static func attach(_ rows: inout [SessionRow], _ paths: AppPaths) {
        let sizes = measure(paths)
        let talks = OriginSync(paths: paths, layout: Layout(paths: paths)).files()
        for index in rows.indices {
            rows[index].talkHere = rows[index].transcripts.contains { talks[$0] != nil }
            let found = rows[index].transcripts.compactMap { sizes[$0] }
            rows[index].size = found.isEmpty ? nil : found.reduce(0, +)
            let folder = rows[index].folder
            rows[index].folderMissing = !folder.isEmpty && !FileManager.default.fileExists(atPath: folder)
        }
    }

    static func total(_ url: URL) -> Int64 {
        guard let info = FileOps.info(url.path) else { return 0 }
        guard info.isDirectory else { return info.size }
        var sum: Int64 = 0
        let keys: [URLResourceKey] = [.fileSizeKey, .isRegularFileKey]
        guard let walker = FileManager.default.enumerator(at: url, includingPropertiesForKeys: keys) else { return 0 }
        for case let item as URL in walker {
            guard let values = try? item.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { continue }
            sum += Int64(values.fileSize ?? 0)
        }
        return sum
    }
}

struct SessionArranger {
    struct Section {
        var key: String
        var sample: SessionRow?
        var members: [SessionRow]
        var shown: [SessionRow]
        var closed: Bool
    }

    var rows: [SessionRow]
    var accounts: [String]
    var titles: [String: String] = [:]
    var scope = SessionScope.all
    var shelf: SessionShelf?
    var search = ""
    var filter = SessionFilter()
    var grouping = SessionGrouping.none
    var sort = SessionSort.activity
    var ascending = false
    var collapsed: Set<String> = []
    var collapsedGroups: Set<String> = []
    var changing: (SessionRow) -> Bool = { _ in false }
    var effective: (SessionRow) -> SessionRow = { $0 }
    var now = Date()

    var filtering: Bool {
        scope != .all || !search.trimmingCharacters(in: .whitespaces).isEmpty || !filter.isEmpty
    }

    func matches(_ row: SessionRow) -> Bool {
        let all = Set(accounts)
        if scope == .partial && all.isSubset(of: row.on) { return false }
        if scope == .changing && !changing(row) { return false }
        if let shelf, !shelf.contains(effective(row), accounts: all) { return false }
        if !filter.passes(row, now: now, accounts: all) { return false }
        let text = search.trimmingCharacters(in: .whitespaces)
        return text.isEmpty || row.title.holds(text) || Self.place(row.folder).holds(text)
    }

    static func place(_ folder: String) -> String {
        guard !folder.contains("/scratch-workspaces/") else { return "" }
        let pieces = folder.components(separatedBy: "/.claude/worktrees/")
        let base = (pieces[0] as NSString).abbreviatingWithTildeInPath
        guard base != "~", !base.isEmpty else { return "" }
        return pieces.count > 1 ? base + " › " + pieces[1] : base
    }

    func foundByPlace(_ row: SessionRow) -> String? {
        let text = search.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, !row.title.holds(text) else { return nil }
        let place = Self.place(row.folder)
        return place.holds(text) ? place : nil
    }

    func count(_ shelf: SessionShelf) -> Int {
        var other = self
        other.shelf = shelf
        return rows.filter(other.matches).count
    }

    func matched() -> (rows: [SessionRow], context: Set<String>) {
        guard filtering || shelf != nil else { return (rows, []) }
        let parents = Dictionary(rows.map { ($0.id, $0.parent) }, uniquingKeysWith: { first, _ in first })
        var hits = Set<String>()
        var kept = Set<String>()
        for row in rows where matches(row) {
            hits.insert(row.id)
            kept.insert(row.id)
            var cursor = parents[row.id] ?? nil
            while let id = cursor, kept.insert(id).inserted {
                cursor = parents[id] ?? nil
            }
        }
        return (rows.filter { kept.contains($0.id) }, kept.subtracting(hits))
    }

    static func below(_ found: (rows: [SessionRow], context: Set<String>)) -> [String: Int] {
        let parents = Dictionary(found.rows.map { ($0.id, $0.parent) }, uniquingKeysWith: { first, _ in first })
        var counts: [String: Int] = [:]
        for row in found.rows where !found.context.contains(row.id) {
            var cursor = row.parent
            while let id = cursor, let next = parents[id] {
                counts[id, default: 0] += 1
                cursor = next
            }
        }
        return counts
    }

    func originLabel(_ row: SessionRow) -> String {
        row.originAccount.flatMap { titles[$0] } ?? row.originEmail ?? row.originAccount ?? "~"
    }

    static func monthKey(_ milliseconds: Int64) -> String {
        let parts = Calendar.current.dateComponents([.year, .month], from: Date(timeIntervalSince1970: Double(milliseconds) / 1000))
        return String(format: "%04d-%02d", parts.year ?? 0, parts.month ?? 0)
    }

    func bucketKey(_ row: SessionRow) -> String {
        switch grouping {
        case .none: return ""
        case .folder: return row.folder
        case .originAccount: return row.originAccount ?? row.originEmail.map { "e:" + $0 } ?? "?"
        case .originHost: return row.originHost ?? row.originHome.map { "h:" + $0 } ?? "?"
        case .lastHost: return row.host ?? "?"
        case .month: return Self.monthKey(row.lastActivity)
        }
    }

    private func compare<T: Comparable>(_ first: T, _ second: T) -> ComparisonResult {
        first < second ? .orderedAscending : first > second ? .orderedDescending : .orderedSame
    }

    func arrange() -> (sections: [Section], rows: [SessionRow], context: Set<String>) {
        let found = matched()
        let source = found.rows
        let present = Set(source.map(\.id))
        let order = Dictionary(source.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: { first, _ in first })
        var children: [String: [SessionRow]] = [:]
        var roots: [SessionRow] = []
        for row in source {
            if let parent = row.parent, present.contains(parent) {
                children[parent, default: []].append(row)
            } else {
                roots.append(row)
            }
        }
        var tops: [String: Int64?] = [:]
        func top(_ row: SessionRow) -> Int64? {
            if let known = tops[row.id] { return known }
            let own = found.context.contains(row.id) ? nil : sort == .size ? row.size : sort == .turns ? row.turns.map(Int64.init) : row.lastActivity
            let value = ([own] + (children[row.id] ?? []).map(top)).compactMap { $0 }.max()
            tops[row.id] = .some(value)
            return value
        }
        func known(_ row: SessionRow) -> Bool {
            switch sort {
            case .size, .turns: return top(row) != nil
            case .origin: return row.originAccount != nil || row.originEmail != nil
            default: return true
            }
        }
        func before(_ first: SessionRow, _ second: SessionRow) -> Bool {
            let (one, two) = (known(first), known(second))
            if one != two { return one }
            let result: ComparisonResult
            switch sort {
            case .activity, .size, .turns: result = compare(top(first) ?? -1, top(second) ?? -1)
            case .created: result = compare(first.created ?? first.lastActivity, second.created ?? second.lastActivity)
            case .title: result = first.title.localizedStandardCompare(second.title)
            case .folder: result = first.folder.localizedStandardCompare(second.folder)
            case .origin: result = originLabel(first).localizedStandardCompare(originLabel(second))
            }
            if result == .orderedSame { return (order[first.id] ?? 0) < (order[second.id] ?? 0) }
            return ascending ? result == .orderedAscending : result == .orderedDescending
        }
        func family(_ row: SessionRow) -> [SessionRow] {
            [row] + (children[row.id] ?? []).flatMap(family)
        }
        var buckets: [String: [SessionRow]] = [:]
        var keys: [String] = []
        for root in roots.sorted(by: before) {
            let key = bucketKey(root)
            if buckets[key] == nil { keys.append(key) }
            buckets[key, default: []].append(root)
        }
        if grouping != .none && (sort == .size || sort == .turns) {
            let total = { (key: String) -> Int64 in
                (buckets[key] ?? []).flatMap(family).filter { !found.context.contains($0.id) }.reduce(Int64(0)) { $0 + (sort == .size ? ($1.size ?? 0) : Int64($1.turns ?? 0)) }
            }
            let sums = Dictionary(keys.map { ($0, total($0)) }, uniquingKeysWith: { first, _ in first })
            let position = Dictionary(keys.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: { first, _ in first })
            keys.sort { first, second in
                let (one, two) = (sums[first] ?? 0, sums[second] ?? 0)
                if one == two { return (position[first] ?? 0) < (position[second] ?? 0) }
                return ascending ? one < two : one > two
            }
        }
        var sections: [Section] = []
        var shownAll: [SessionRow] = []
        for key in keys {
            let members = buckets[key] ?? []
            let closed = grouping != .none && collapsedGroups.contains(key)
            var shown: [SessionRow] = []
            func emit(_ row: SessionRow) {
                shown.append(row)
                guard filtering || !collapsed.contains(row.id) else { return }
                for child in (children[row.id] ?? []).sorted(by: before) {
                    emit(child)
                }
            }
            if !closed { members.forEach(emit) }
            sections.append(Section(key: key, sample: members.first, members: members.flatMap(family), shown: shown, closed: closed))
            shownAll += shown
        }
        return (sections, shownAll, found.context)
    }
}

struct SessionQuery: Codable {
    var scope: String?
    var shelf: String?
    var search: String?
    var group: String?
    var sort: String?
    var ascending: Bool?
    var on: [String]?
    var off: [String]?
    var originAccounts: [String]?
    var originHosts: [String]?
    var lastHosts: [String]?
    var periods: [String]?
    var pins: [Bool]?
    var archive: [Bool]?
    var deleted: [String]?
    var flags: [String]?

    func arranger(rows: [SessionRow], accounts: [Account]) -> SessionArranger {
        var filter = SessionFilter()
        for account in on ?? [] { filter.accounts[account] = .on }
        for account in off ?? [] { filter.accounts[account] = .off }
        filter.originAccounts = Set(originAccounts ?? [])
        filter.originHosts = Set(originHosts ?? [])
        filter.lastHosts = Set(lastHosts ?? [])
        filter.periods = Set((periods ?? []).compactMap(SessionPeriod.init(rawValue:)))
        filter.pins = Set(pins ?? [])
        filter.archive = Set(archive ?? [])
        filter.deleted = Set((deleted ?? []).compactMap(SessionRemoval.init(rawValue:)))
        filter.flags = Set((flags ?? []).compactMap(SessionFlag.init(rawValue:)))
        return SessionArranger(rows: rows, accounts: accounts.map(\.id),
                               titles: Dictionary(accounts.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first }),
                               scope: SessionScope(rawValue: scope ?? "") ?? .all, shelf: shelf.flatMap(SessionShelf.init(rawValue:)),
                               search: search ?? "", filter: filter,
                               grouping: SessionGrouping(rawValue: group ?? "") ?? .none, sort: SessionSort(rawValue: sort ?? "") ?? .activity,
                               ascending: ascending ?? false)
    }
}
