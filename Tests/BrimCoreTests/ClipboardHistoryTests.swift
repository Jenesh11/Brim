import BrimCore
import Foundation
import Testing

@Suite("Clipboard history")
struct ClipboardHistoryTests {
    private func entry(_ text: String, pinned: Bool = false, at date: Date = Date()) -> ClipboardEntry {
        ClipboardEntry(kind: ClipboardClassifier.kind(for: text), text: text, createdAt: date, isPinned: pinned, contentHash: ContentHasher.hash(text))
    }

    @Test func newestEntriesComeFirst() {
        var history = ClipboardHistory(limit: 10)
        history.insert(entry("one"))
        history.insert(entry("two"))
        #expect(history.entries.map(\.text) == ["two", "one"])
    }

    @Test func copyingTheSameThingAgainMovesItToTheTop() {
        var history = ClipboardHistory(limit: 10)
        history.insert(entry("one"))
        history.insert(entry("two"))
        let dropped = history.insert(entry("one"))
        #expect(history.entries.map(\.text) == ["one", "two"])
        #expect(dropped.count == 1)
    }

    @Test func limitDropsTheOldestUnpinnedEntries() {
        var history = ClipboardHistory(limit: 2)
        history.insert(entry("pinned", pinned: true))
        history.insert(entry("a"))
        history.insert(entry("b"))
        let dropped = history.insert(entry("c"))
        #expect(dropped.map(\.text) == ["a"])
        #expect(history.entries.map(\.text) == ["c", "b", "pinned"])
    }

    @Test func clearingKeepsPinnedEntries() {
        var history = ClipboardHistory(limit: 10)
        history.insert(entry("keep", pinned: true))
        history.insert(entry("drop"))
        let removed = history.clearUnpinned()
        #expect(removed.map(\.text) == ["drop"])
        #expect(history.entries.map(\.text) == ["keep"])
    }

    @Test func filtersAndSearch() {
        var history = ClipboardHistory(limit: 10)
        history.insert(entry("https://example.com/page"))
        history.insert(entry("#FF8800"))
        history.insert(entry("Meeting notes for Tuesday"))
        #expect(history.filtered(.links).count == 1)
        #expect(history.filtered(.text).count == 2)
        #expect(history.filtered(.all, query: "tuesday").count == 1)
        #expect(history.filtered(.all, query: "  ").count == 3)
    }

    @Test func togglingAPin() throws {
        var history = ClipboardHistory(limit: 10)
        history.insert(entry("x"))
        let id = try #require(history.entries.first?.id)
        history.togglePin(id: id)
        #expect(history.filtered(.pinned).count == 1)
    }

    @Test func classifier() {
        #expect(ClipboardClassifier.kind(for: "https://apple.com") == .link)
        #expect(ClipboardClassifier.kind(for: " http://localhost:8080/x ") == .link)
        #expect(ClipboardClassifier.kind(for: "mailto:hi@example.com") == .link)
        #expect(ClipboardClassifier.kind(for: "not a link https://apple.com") == .text)
        #expect(ClipboardClassifier.kind(for: "#abc") == .color)
        #expect(ClipboardClassifier.kind(for: "#12345678") == .color)
        #expect(ClipboardClassifier.kind(for: "#12345") == .text)
        #expect(ClipboardClassifier.kind(for: "hello") == .text)
    }

    @Test func hexColorParsing() throws {
        let color = try #require(ClipboardClassifier.hexColor("#F80"))
        #expect(color.red == 1)
        #expect(abs(color.green - 0x88 / 255.0) < 0.0001)
        #expect(color.blue == 0)
        #expect(color.alpha == 1)
    }

    @Test func hashesAreStable() {
        #expect(ContentHasher.hash("abc") == ContentHasher.hash("abc"))
        #expect(ContentHasher.hash("abc") != ContentHasher.hash("abd"))
        #expect(ContentHasher.hash("abc").count == 32)
    }
}
