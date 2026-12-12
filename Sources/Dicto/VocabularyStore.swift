import Foundation

// MARK: - Model

/// A custom term (proper noun, acronym, invented word…) with optional mis-transcription aliases.
struct VocabularyEntry: Codable, Identifiable, Hashable {
    var id: UUID
    /// Canonical spelling that must end up in the pasted text, e.g. "Efimer".
    var term: String
    /// Variants Whisper tends to produce instead, e.g. ["efímero", "efimer"].
    var aliases: [String]

    init(id: UUID = UUID(), term: String, aliases: [String] = []) {
        self.id = id
        self.term = term
        self.aliases = aliases
    }

    /// Splits user input ("efímero, efimer") into clean, de-duplicated aliases.
    static func parseAliases(_ raw: String) -> [String] {
        var seen = Set<String>()
        return raw
            .split(whereSeparator: { $0 == "," || $0 == "\n" || $0 == ";" })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert(TextNormalizer.key($0)).inserted }
    }
}

enum VocabularyError: LocalizedError {
    case emptyTerm
    case duplicateTerm(String)

    var errorDescription: String? {
        switch self {
        case .emptyTerm: "The term cannot be empty."
        case .duplicateTerm(let term): "An entry for “\(term)” already exists."
        }
    }
}

enum TextNormalizer {
    /// Case-insensitive, whitespace-collapsed key used to compare terms and aliases.
    static func key(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
    }
}

// MARK: - Post-processing engine

/// Pure text engine: replaces aliases (and case variants of the term itself) with the canonical term,
/// respecting word boundaries. Built once per vocabulary change, applied to every transcription.
struct VocabularyPostProcessor {
    private let regex: NSRegularExpression?
    private let canonicalByKey: [String: String]

    init(entries: [VocabularyEntry]) {
        var map: [String: String] = [:]
        // Canonical terms first, so a term always wins over an alias of another entry.
        for entry in entries {
            let term = entry.term.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = TextNormalizer.key(term)
            if !key.isEmpty, map[key] == nil { map[key] = term }
        }
        for entry in entries {
            let term = entry.term.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !term.isEmpty else { continue }
            for alias in entry.aliases {
                let key = TextNormalizer.key(alias)
                if !key.isEmpty, map[key] == nil { map[key] = term }
            }
        }
        canonicalByKey = map

        // Longest variants first so "open ai api" wins over "open ai".
        let alternatives = map.keys
            .sorted { $0.count > $1.count }
            .map { key in
                key.split(separator: " ")
                    .map { NSRegularExpression.escapedPattern(for: String($0)) }
                    .joined(separator: "\\s+")
            }
        if alternatives.isEmpty {
            regex = nil
        } else {
            // Unicode-aware word boundaries: no letter/digit/underscore directly before or after.
            let pattern = "(?<![\\p{L}\\p{N}_])(?:\(alternatives.joined(separator: "|")))(?![\\p{L}\\p{N}_])"
            regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
        }
    }

    func apply(to text: String) -> String {
        guard let regex, !text.isEmpty else { return text }
        let mutable = NSMutableString(string: text)
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: (text as NSString).length))
        // Replace from the end so earlier ranges stay valid.
        for match in matches.reversed() {
            let found = mutable.substring(with: match.range)
            guard let canonical = canonicalByKey[TextNormalizer.key(found)], canonical != found else { continue }
            mutable.replaceCharacters(in: match.range, with: canonical)
        }
        return mutable as String
    }
}

// MARK: - Store

/// Persistent vocabulary at `~/Library/Application Support/Dicto/vocabulary.json`.
@MainActor
final class VocabularyStore: ObservableObject {
    @Published private(set) var entries: [VocabularyEntry] = []
    /// Set when the file on disk could not be read; surfaced in Settings.
    @Published private(set) var loadWarning: String?

    private let fileURL: URL
    private var processor = VocabularyPostProcessor(entries: [])

    nonisolated static var defaultFileURL: URL {
        AppPaths.supportDirectory.appendingPathComponent("vocabulary.json")
    }

    init(fileURL: URL = VocabularyStore.defaultFileURL) {
        self.fileURL = fileURL
        load()
    }

    /// Canonical terms, in order, used to build the Whisper prompt.
    var promptTerms: [String] { entries.map(\.term) }

    func postProcess(_ text: String) -> String { processor.apply(to: text) }

    // MARK: Editing

    func add(term: String, aliases: [String]) throws {
        let term = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { throw VocabularyError.emptyTerm }
        guard !contains(term: term, excluding: nil) else { throw VocabularyError.duplicateTerm(term) }
        entries.append(VocabularyEntry(term: term, aliases: aliases))
        try commit()
    }

    func update(id: UUID, term: String, aliases: [String]) throws {
        let term = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { throw VocabularyError.emptyTerm }
        guard !contains(term: term, excluding: id) else { throw VocabularyError.duplicateTerm(term) }
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[index].term = term
        entries[index].aliases = aliases
        try commit()
    }

    func remove(ids: Set<UUID>) throws {
        entries.removeAll { ids.contains($0.id) }
        try commit()
    }

    // MARK: Import / export

    func exportEntries(to url: URL) throws {
        try Self.encoder.encode(entries).write(to: url, options: .atomic)
    }

    /// Merges entries from a JSON file: same term (case-insensitive) → aliases are unioned. Returns entries added or changed.
    @discardableResult
    func importEntries(from url: URL) throws -> Int {
        let incoming = try JSONDecoder().decode([VocabularyEntry].self, from: Data(contentsOf: url))
        var changed = 0
        for item in incoming {
            let term = item.term.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !term.isEmpty else { continue }
            if let index = entries.firstIndex(where: { TextNormalizer.key($0.term) == TextNormalizer.key(term) }) {
                var seen = Set(entries[index].aliases.map(TextNormalizer.key))
                let newAliases = item.aliases.filter { seen.insert(TextNormalizer.key($0)).inserted }
                if !newAliases.isEmpty {
                    entries[index].aliases += newAliases
                    changed += 1
                }
            } else {
                entries.append(VocabularyEntry(term: term, aliases: item.aliases))
                changed += 1
            }
        }
        try commit()
        return changed
    }

    // MARK: Persistence

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }()

    private func contains(term: String, excluding id: UUID?) -> Bool {
        let key = TextNormalizer.key(term)
        return entries.contains { $0.id != id && TextNormalizer.key($0.term) == key }
    }

    private func commit() throws {
        processor = VocabularyPostProcessor(entries: entries)
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Self.encoder.encode(entries).write(to: fileURL, options: .atomic)
    }

    private func load() {
        defer { processor = VocabularyPostProcessor(entries: entries) }
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        do {
            entries = try JSONDecoder().decode([VocabularyEntry].self, from: Data(contentsOf: fileURL))
        } catch {
            // Never overwrite a file we could not parse: move it aside first.
            let backup = fileURL.deletingLastPathComponent()
                .appendingPathComponent("vocabulary.corrupt-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: fileURL, to: backup)
            loadWarning = "Could not read vocabulary.json (\(error.localizedDescription)). A copy was saved as \(backup.lastPathComponent)."
        }
    }
}
