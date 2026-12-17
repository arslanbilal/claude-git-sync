import Foundation

struct SessionMoves {
    var accounts: [String]
    var rows: [SessionRow] = []
    var pending: [SessionCell: Bool] = [:]
    var archive: [String: Bool] = [:]

    private var known: Set<String> { Set(accounts) }

    func effective(_ row: SessionRow) -> SessionRow {
        var copy = row
        for account in accounts {
            guard let change = pending[SessionCell(row: row.id, account: account)] else { continue }
            if change {
                copy.on.insert(account)
                copy.parked.remove(account)
            } else if copy.on.remove(account) != nil {
                copy.parked.insert(account)
            }
        }
        for account in row.aside where pending[SessionCell(row: row.id, account: account)] == false { copy.aside.remove(account) }
        if let archived = archive[row.id] { copy.archived = archived }
        return copy
    }

    func wanted(_ row: SessionRow, _ account: String) -> Bool {
        pending[SessionCell(row: row.id, account: account)] ?? row.on.contains(account)
    }

    func gone(_ row: SessionRow) -> Bool {
        SessionShelf.gone(effective(row), accounts: known)
    }

    func changed(_ row: SessionRow) -> Bool {
        archive[row.id] != nil || pending.contains { $0.key.row == row.id }
    }

    func can(_ row: SessionRow, _ shelf: SessionShelf) -> Bool {
        let shown = effective(row)
        let current = SessionShelf.of(shown, accounts: known)
        guard shelf != .all, current != shelf else { return false }
        return !shown.on.isEmpty || (shelf != .deleted && current == .deleted && !shown.parked.isDisjoint(with: known))
    }

    private func moving(_ row: SessionRow, _ shelf: SessionShelf) -> [SessionRow] {
        if shelf == .deleted {
            return Assigner.family(of: row.id, in: rows).filter { member in
                accounts.contains { wanted(row, $0) && wanted(member, $0) && (member.id == row.id || !member.detached.contains($0)) }
            }
        }
        return gone(row) ? Assigner.family(of: row.id, in: rows).filter(gone) : [row]
    }

    func affected(_ ids: Set<String>, to shelf: SessionShelf) -> (picked: [SessionRow], along: [SessionRow]) {
        let picked = rows.filter { ids.contains($0.id) && can($0, shelf) }
        var seen = ids
        let along = picked.flatMap { moving($0, shelf) }.filter { seen.insert($0.id).inserted }
        return (picked, along)
    }

    func purgeable(_ ids: Set<String>) -> [SessionRow] {
        rows.filter { ids.contains($0.id) && !changed($0) && SessionShelf.gone($0, accounts: known) }
    }

    mutating func send(_ ids: Set<String>, to shelf: SessionShelf) {
        for row in affected(ids, to: shelf).picked where can(row, shelf) {
            let members = moving(row, shelf)
            if shelf == .deleted {
                for account in accounts where wanted(row, account) {
                    for member in Assigner.family(of: row.id, in: members, account: account) {
                        pending[SessionCell(row: member.id, account: account)] = member.on.contains(account) ? false : nil
                    }
                }
                for member in members where gone(member) {
                    archive[member.id] = nil
                    for account in member.aside { pending[SessionCell(row: member.id, account: account)] = false }
                }
                continue
            }
            let back = gone(row)
            for member in members {
                if back {
                    for account in accounts {
                        let cell = SessionCell(row: member.id, account: account)
                        guard member.parked.contains(account) || pending[cell] == false else { continue }
                        pending[cell] = member.on.contains(account) ? nil : true
                    }
                }
                for account in member.aside { pending[SessionCell(row: member.id, account: account)] = nil }
                let archived = shelf == .archived
                archive[member.id] = member.archived == archived ? nil : archived
            }
        }
    }

    mutating func undo(_ ids: Set<String>) {
        archive = archive.filter { !ids.contains($0.key) }
        pending = pending.filter { !ids.contains($0.key.row) }
    }
}
