import SwiftUI

struct AccountTint {
    var fill: Color
    var soft: Color
    var ink: Color
}

enum AccountMarks {
    static let tints: [AccountTint] = [
        AccountTint(fill: Color(0x6352C9, 0x7667DB), soft: Color(0xE9E6FB, 0x37305F), ink: Color(0x6352C9, 0xC4BBFF)),
        AccountTint(fill: Color(0x14795A, 0x1B8C69), soft: Color(0xDDF2E9, 0x1A4233), ink: Color(0x14795A, 0x7FDDBB)),
        AccountTint(fill: Color(0x1F5FA8, 0x2F76C6), soft: Color(0xDFEAF7, 0x1F3D5E), ink: Color(0x1F5FA8, 0x9CC8F7)),
        AccountTint(fill: Color(0xB5451F, 0xC4552E), soft: Color(0xFAE7E0, 0x532A1B), ink: Color(0xB5451F, 0xFFB49A)),
        AccountTint(fill: Color(0xB23A66, 0xC24C78), soft: Color(0xFAE4EC, 0x522436), ink: Color(0xB23A66, 0xFFAFCB)),
        AccountTint(fill: Color(0x8F5A0E, 0xA76D1A), soft: Color(0xF8ECD7, 0x4A3614), ink: Color(0x8F5A0E, 0xF1C37C)),
        AccountTint(fill: Color(0x4C7717, 0x5E8E22), soft: Color(0xE9F2DC, 0x2F4318), ink: Color(0x4C7717, 0xB9DE88)),
        AccountTint(fill: Color(0x62666E, 0x7A7F88), soft: Color(0xECEDEF, 0x3E4147), ink: Color(0x62666E, 0xC9CDD5)),
    ]

    static func words(_ text: String) -> [String] {
        var result: [String] = []
        var current = ""
        var digits: Bool?
        for character in text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en")) {
            guard character.isASCII, character.isLetter || character.isNumber else {
                if !current.isEmpty { result.append(current) }
                current = ""
                digits = nil
                continue
            }
            if let digits, digits != character.isNumber, !current.isEmpty {
                result.append(current)
                current = ""
            }
            current.append(character)
            digits = character.isNumber
        }
        if !current.isEmpty { result.append(current) }
        return result
    }

    static func labels(_ addresses: [(id: String, address: String)]) -> [String: String] {
        let ordered = addresses.sorted { ($0.address.lowercased(), $0.id) < ($1.address.lowercased(), $1.id) }
        var parts: [String: (name: [String], domain: [String])] = [:]
        var firsts: [String: String] = [:]
        for item in ordered {
            let pieces = item.address.split(separator: "@", maxSplits: 1).map(String.init)
            let name = words(pieces.first ?? item.address)
            let domain = pieces.count > 1 ? words(pieces[1]) : []
            parts[item.id] = (name, domain)
            firsts[item.id] = (name.first?.first).map { String($0).uppercased() } ?? "?"
        }
        var labels: [String: String] = [:]
        let groups = Dictionary(grouping: ordered.map(\.id), by: { firsts[$0] ?? "?" })
        for (first, members) in groups {
            guard members.count > 1 else {
                labels[members[0]] = first
                continue
            }
            var taken = Set<String>()
            for id in ordered.map(\.id) where members.contains(id) {
                let (name, domain) = parts[id] ?? ([], [])
                let letters = Array(name.joined())
                var candidates: [String] = []
                if name.count > 1, let second = name[1].first { candidates.append(String(second)) }
                if letters.count > 1, let last = letters.last { candidates.append(String(last)) }
                if let initial = domain.first?.first { candidates.append(String(initial)) }
                candidates += letters.dropFirst().map(String.init)
                candidates += (1...99).map(String.init)
                let chosen = candidates.map { first + $0.uppercased() }.first { !taken.contains($0) } ?? first
                taken.insert(chosen)
                labels[id] = chosen
            }
        }
        return labels
    }

    static func tintOrder(_ addresses: [(id: String, address: String)]) -> [String: Int] {
        let ordered = addresses.sorted { ($0.address.lowercased(), $0.id) < ($1.address.lowercased(), $1.id) }
        return Dictionary(uniqueKeysWithValues: ordered.enumerated().map { ($0.element.id, $0.offset % tints.count) })
    }
}
