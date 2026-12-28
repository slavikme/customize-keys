import Foundation

/// Which light belongs to which key. A device's lights form a grid, and this names the keys in it.
///
/// Written as one line of text for each row, with a word for each column: a key name such as `razer.m1`,
/// where `keyboard.` can be left out, or `-` for a place without a light or without a key the app can name.
public struct KeyLights: Equatable, Sendable {
    public struct Position: Hashable, Sendable {
        public let row: Int, column: Int
        public init(row: Int, column: Int) { self.row = row; self.column = column }
    }

    public let rows: [[KeyID?]]
    public let positions: [KeyID: Position]
    public var columns: Int { rows.first?.count ?? 0 }

    /// Nil if a name is unknown or used twice, or if the rows differ in length.
    public init?(_ text: String) {
        var rows: [[KeyID?]] = [], positions: [KeyID: Position] = [:]
        for line in text.split(separator: "\n") {
            var row: [KeyID?] = []
            for word in line.split(separator: " ") {
                guard word != "-" else { row.append(nil); continue }
                guard let key = KeyID(word.contains(".") ? String(word) : "keyboard.\(word)"), positions[key] == nil else { return nil }
                positions[key] = Position(row: rows.count, column: row.count)
                row.append(key)
            }
            rows.append(row)
        }
        guard let width = rows.first?.count, width > 0, rows.allSatisfy({ $0.count == width }) else { return nil }
        self.rows = rows; self.positions = positions
    }

    /// The form `init` reads, with the columns lined up.
    public var text: String {
        let words = rows.map { row in
            row.map { key in key.map { $0.description.hasPrefix("keyboard.") ? String($0.description.dropFirst(9)) : $0.description } ?? "-" }
        }
        let widths = (0..<columns).map { column in words.map { $0[column].count }.max() ?? 0 }
        return words.map { row in
            zip(row, widths).map { $0.padding(toLength: $1, withPad: " ", startingAt: 0) }.joined(separator: " ").trimmingCharacters(in: .whitespaces)
        }.joined(separator: "\n")
    }

    /// Every light's colour. Lights without a known key get the colour for all keys, so none stays dark.
    func frame(_ lighting: Lighting) -> [[Lighting.RGB]] {
        rows.map { row in row.map { key in key.flatMap { lighting.keys[$0] } ?? lighting.color ?? .white } }
    }
}
