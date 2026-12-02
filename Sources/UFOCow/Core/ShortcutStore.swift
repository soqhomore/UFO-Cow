import Foundation

struct ShortcutEntry: Codable, Equatable {
    let id: String
    var group: String
    var name: String
    var keys: String
    let feature: String?
    var function: String { feature ?? "기타" }
    let initial: Bool
    let hint: String?

    init(_ id: String, _ group: String, _ name: String, _ keys: String, feature: String? = nil, initial: Bool = false, hint: String? = nil) {
        self.id = id
        self.group = group
        self.name = name
        self.keys = keys
        self.feature = feature
        self.initial = initial
        self.hint = hint
    }

    var isCustom: Bool { id.hasPrefix("user.") }

    static func groups(_ entries: [Self]) -> [(String, [Self])] {
        var names: [String] = []
        var rows: [String: [Self]] = [:]
        for entry in entries {
            if rows[entry.group] == nil { names.append(entry.group) }
            rows[entry.group, default: []].append(entry)
        }
        return names.map { ($0, rows[$0] ?? []) }
    }

    static func keySearch(_ input: String) -> String {
        let aliases = ["cmd": "⌘", "command": "⌘", "opt": "⌥", "alt": "⌥", "option": "⌥",
                       "shift": "⇧", "ctrl": "⌃", "control": "⌃", "enter": "return"]
        var compact = input.lowercased().split(whereSeparator: { $0.isWhitespace || $0 == "+" })
            .map { aliases[String($0)] ?? String($0) }.joined()
        if input.hasSuffix("+") { compact += "+" }
        let modifiers = "⌃⌥⇧⌘".filter { compact.contains($0) }
        return modifiers + compact.filter { !modifiers.contains($0) }
    }
}

final class ShortcutStore {
    private struct State: Codable {
        var selected: Set<String>
        var custom: [ShortcutEntry]
    }

    private let defaults: UserDefaults
    private let storageKey = "shortcutLibrary.v1"
    private var state: State

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let saved = defaults.data(forKey: storageKey)
        state = saved.flatMap { try? JSONDecoder().decode(State.self, from: $0) }
            ?? State(selected: Set(ShortcutEntry.catalog.filter(\.initial).map(\.id)), custom: [])
    }

    func contains(_ entry: ShortcutEntry) -> Bool { state.selected.contains(entry.id) }

    func entries(selectedOnly: Bool, query: String = "") -> [ShortcutEntry] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = ShortcutEntry.keySearch(term)
        return (ShortcutEntry.catalog + state.custom).filter { entry in
            guard !selectedOnly || contains(entry) else { return false }
            return term.isEmpty || entry.name.localizedCaseInsensitiveContains(term)
                || entry.group.localizedCaseInsensitiveContains(term)
                || (!key.isEmpty && ShortcutEntry.keySearch(entry.keys).contains(key))
        }
    }

    func select(_ entry: ShortcutEntry, enabled: Bool) {
        select([entry], enabled: enabled)
    }

    func select(_ entries: [ShortcutEntry], enabled: Bool) {
        let ids = entries.map(\.id)
        if enabled { state.selected.formUnion(ids) } else { state.selected.subtract(ids) }
        save()
    }

    @discardableResult
    func put(id: String?, group: String, name: String, keys: String, feature: String? = nil) -> Bool {
        let values = [group, name, keys].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard values.allSatisfy({ !$0.isEmpty }) else { return false }
        let entry = ShortcutEntry(id ?? "user." + UUID().uuidString, values[0], values[1], values[2], feature: feature)
        if let id {
            guard let i = state.custom.firstIndex(where: { $0.id == id }) else { return false }
            state.custom[i] = entry
        } else {
            state.custom.append(entry)
            state.selected.insert(entry.id)
        }
        save()
        return true
    }

    func remove(_ entry: ShortcutEntry) {
        guard entry.isCustom else { return }
        state.custom.removeAll { $0.id == entry.id }
        state.selected.remove(entry.id)
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(state) { defaults.set(data, forKey: storageKey) }
    }
}
