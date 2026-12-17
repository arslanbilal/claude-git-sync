import Foundation

struct ColumnPlan: Equatable {
    struct Column: Equatable {
        var id: String
        var least: CGFloat
        var ideal: CGFloat
    }

    static let title = "title"
    static let titleLeast: CGFloat = 200

    var columns: [Column]
    var widths: [CGFloat]

    init(total: CGFloat, columns: [Column], chosen: [String: Double]) {
        var rest = columns.map { max($0.least, chosen[$0.id].map { CGFloat($0) } ?? $0.ideal) }
        let room = max(0, total - Self.titleLeast)
        let sum = rest.reduce(0, +)
        let slack = zip(rest, columns).map { $0 - $1.least }
        let spare = slack.reduce(0, +)
        if sum > room, spare > 0 {
            let cut = min(spare, sum - room)
            rest = zip(rest, slack).map { $0 - cut * $1 / spare }
        }
        rest = rest.map { $0.rounded(.down) }
        self.columns = [Column(id: Self.title, least: Self.titleLeast, ideal: Self.titleLeast)] + columns
        widths = [max(60, total - rest.reduce(0, +))] + rest
    }

    func width(_ id: String) -> CGFloat {
        columns.firstIndex { $0.id == id }.map { widths[$0] } ?? 0
    }

    func dragged(divider: Int, by distance: CGFloat) -> ColumnPlan {
        guard divider > 0, divider < widths.count else { return self }
        var copy = self
        var need = abs(distance).rounded()
        let givers = distance > 0 ? Array(divider..<widths.count) : Array((0..<divider).reversed())
        var taken: CGFloat = 0
        for index in givers where need > 0 {
            let give = min(need, max(0, copy.widths[index] - columns[index].least))
            copy.widths[index] -= give
            need -= give
            taken += give
        }
        copy.widths[distance > 0 ? divider - 1 : divider] += taken
        return copy
    }

    var chosen: [String: Double] {
        Dictionary(uniqueKeysWithValues: zip(columns, widths).dropFirst().map { ($0.id, Double($1)) })
    }
}
