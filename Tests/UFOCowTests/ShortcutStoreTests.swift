import Foundation
import Testing

struct ShortcutStoreTests {
    @Test func 목록과_직접_만든_항목을_복원한다() throws {
        let suite = "ufo-shortcuts-" + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = ShortcutStore(defaults: defaults)
        let initial = store.entries(selectedOnly: true)
        #expect(initial.count == 30)
        #expect(initial.first?.keys == "⌘⌥W")
        #expect(Set(ShortcutEntry.catalog.map(\.id)).count == ShortcutEntry.catalog.count)
        for entry in initial { store.select(entry, enabled: false) }
        let reopened = ShortcutStore(defaults: defaults)
        #expect(reopened.entries(selectedOnly: true).isEmpty)
        let first = try #require(initial.first)
        reopened.select(first, enabled: true)
        #expect(reopened.entries(selectedOnly: true) == [first])
        #expect(!reopened.put(id: nil, group: "앱", name: "  ", keys: "X"))
        #expect(reopened.put(id: nil, group: "작업", name: "실행", keys: "⌘클릭"))
        let item = try #require(reopened.entries(selectedOnly: true, query: "작업").first)
        reopened.select(item, enabled: false)
        #expect(reopened.put(id: item.id, group: "디자인", name: "검사", keys: "⌘I"))
        let restored = ShortcutStore(defaults: defaults)
        #expect(restored.entries(selectedOnly: true).count == 1)
        let edited = try #require(restored.entries(selectedOnly: false, query: "디자인").first)
        #expect(edited.id == item.id && edited.keys == "⌘I")
        restored.remove(edited)
        #expect(ShortcutStore(defaults: defaults).entries(selectedOnly: false, query: "디자인").isEmpty)
    }

    @Test func 영문과_기호_검색_결과가_같다() {
        for query in ["cmd opt w", "Option + Command + W", "⌥⌘W"] {
            #expect(ShortcutEntry.keySearch(query) == ShortcutEntry.keySearch("⌘⌥W"))
        }
        #expect(ShortcutEntry.keySearch("cmd + +") == ShortcutEntry.keySearch("⌘+"))
    }
}
