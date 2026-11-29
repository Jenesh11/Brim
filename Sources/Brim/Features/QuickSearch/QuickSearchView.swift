import AppKit
import Observation
import SwiftUI

/// Search engines and recent searches.
@MainActor
@Observable
final class QuickSearchStore {
    struct Engine: Identifiable, Equatable {
        let id: String
        let name: String
        let symbol: String
        let color: Color
        let template: String

        func url(for query: String) -> URL? {
            let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&+=?#"))) ?? query
            return URL(string: template.replacingOccurrences(of: "%s", with: encoded))
        }
    }

    static let engines: [Engine] = [
        Engine(id: "google", name: "Google", symbol: "g.circle.fill", color: Color(red: 0.26, green: 0.52, blue: 0.96), template: "https://www.google.com/search?q=%s"),
        Engine(id: "duckduckgo", name: "DuckDuckGo", symbol: "d.circle.fill", color: Color(red: 0.87, green: 0.35, blue: 0.2), template: "https://duckduckgo.com/?q=%s"),
        Engine(id: "bing", name: "Bing", symbol: "b.circle.fill", color: Color(red: 0.0, green: 0.6, blue: 0.75), template: "https://www.bing.com/search?q=%s"),
        Engine(id: "perplexity", name: "Perplexity", symbol: "sparkle", color: Color(red: 0.13, green: 0.6, blue: 0.6), template: "https://www.perplexity.ai/search?q=%s"),
        Engine(id: "claude", name: "Claude", symbol: "asterisk", color: Color(red: 0.85, green: 0.47, blue: 0.34), template: "https://claude.ai/new?q=%s"),
        Engine(id: "youtube", name: "YouTube", symbol: "play.rectangle.fill", color: Color(red: 1.0, green: 0.2, blue: 0.2), template: "https://www.youtube.com/results?search_query=%s"),
        Engine(id: "github", name: "GitHub", symbol: "chevron.left.forwardslash.chevron.right", color: Color(white: 0.85), template: "https://github.com/search?q=%s"),
        Engine(id: "wikipedia", name: "Wikipedia", symbol: "w.circle.fill", color: Color(white: 0.8), template: "https://en.wikipedia.org/w/index.php?search=%s"),
        Engine(id: "maps", name: "Maps", symbol: "map.fill", color: Color(red: 0.3, green: 0.8, blue: 0.45), template: "maps://?q=%s"),
        Engine(id: "amazon", name: "Amazon", symbol: "cart.fill", color: Color(red: 1.0, green: 0.6, blue: 0.0), template: "https://www.amazon.com/s?k=%s"),
    ]

    var query = ""
    private(set) var recents: [String] = Prefs.value("searchRecents", [String]())
    private(set) var downloadProgress: Double?

    func search(_ text: String, engine: Engine) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        remember(trimmed)
        if let url = Self.directURL(trimmed) {
            NSWorkspace.shared.open(url)
        } else if let url = engine.url(for: trimmed) {
            NSWorkspace.shared.open(url)
        }
    }

    /// A typed address ("apple.com", "https://…") opens directly.
    static func directURL(_ text: String) -> URL? {
        guard !text.contains(" ") else { return nil }
        if text.hasPrefix("http://") || text.hasPrefix("https://") { return URL(string: text) }
        let pattern = #"^[a-z0-9-]+(\.[a-z0-9-]+)*\.[a-z]{2,}(:\d+)?(/.*)?$"#
        guard text.lowercased().range(of: pattern, options: .regularExpression) != nil else { return nil }
        return URL(string: "https://" + text)
    }

    /// Downloads a link to the Downloads folder and reveals it.
    func download(_ text: String, done: @escaping (Bool) -> Void) {
        guard let url = Self.directURL(text.trimmingCharacters(in: .whitespaces)), downloadProgress == nil else { return done(false) }
        downloadProgress = 0
        Task {
            defer { downloadProgress = nil }
            do {
                let (temporary, response) = try await URLSession.shared.download(from: url)
                let name = response.suggestedFilename ?? url.lastPathComponent
                let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
                var destination = folder.appendingPathComponent(name.isEmpty ? "download" : name)
                var counter = 2
                while FileManager.default.fileExists(atPath: destination.path) {
                    let base = (name as NSString).deletingPathExtension
                    let ext = (name as NSString).pathExtension
                    destination = folder.appendingPathComponent(ext.isEmpty ? "\(base) \(counter)" : "\(base) \(counter).\(ext)")
                    counter += 1
                }
                try FileManager.default.moveItem(at: temporary, to: destination)
                NSWorkspace.shared.activateFileViewerSelecting([destination])
                remember(text)
                done(true)
            } catch {
                done(false)
            }
        }
    }

    func remember(_ text: String) {
        recents.removeAll { $0.caseInsensitiveCompare(text) == .orderedSame }
        recents.insert(text, at: 0)
        recents = Array(recents.prefix(8))
        Prefs.set(recents, "searchRecents")
    }

    func forget(_ text: String) {
        recents.removeAll { $0 == text }
        Prefs.set(recents, "searchRecents")
    }

    func clearRecents() {
        recents.removeAll()
        Prefs.set(recents, "searchRecents")
    }
}

/// One field for the web: pick an engine with ⌘1–9, press Return to search, ⌘Return to
/// download a link.
struct QuickSearchView: View {
    @Environment(QuickSearchStore.self) private var store
    @Environment(AppSettings.self) private var settings
    @Environment(NotchModel.self) private var model
    @Environment(ActivityCenter.self) private var activities

    var body: some View {
        @Bindable var store = store
        let engine = currentEngine
        VStack(alignment: .leading, spacing: 9) {
            NotchField(symbol: engine.symbol, symbolTint: engine.color, placeholder: "Search \(engine.name)", text: $store.query, font: .notch(14), height: 36, onSubmit: submit) {
                if store.downloadProgress != nil {
                    ProgressView().controlSize(.small)
                } else if !store.query.isEmpty {
                    Image(systemName: "return")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Theme.tertiary)
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(Array(QuickSearchStore.engines.enumerated()), id: \.element.id) { index, item in
                        EngineChip(engine: item, number: index < 9 ? index + 1 : nil, isSelected: item.id == engine.id) {
                            withAnimation(Motion.animation(.micro, settings)) { settings.searchEngine = item.id }
                        }
                    }
                }
            }
            HStack {
                NotchSectionTitle("Recent")
                Spacer()
                if !store.recents.isEmpty {
                    Button("Clear") { withAnimation(Motion.animation(.content, settings)) { store.clearRecents() } }
                        .buttonStyle(PressableStyle(pressedScale: 0.92))
                        .font(.notch(10.5, weight: .semibold))
                        .foregroundStyle(Theme.tertiary)
                }
            }
            if store.recents.isEmpty {
                Text("Your searches appear here.")
                    .font(.notch(11))
                    .foregroundStyle(Theme.tertiary)
                    .padding(.horizontal, 2)
            } else {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 2) {
                    ForEach(store.recents, id: \.self) { recent in
                        RecentRow(text: recent) { store.search(recent, engine: engine) }
                    }
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 14) {
                KeyHint(keys: ["↩"], label: "Search")
                KeyHint(keys: ["⌘", "1–9"], label: "Engine")
                KeyHint(keys: ["⌘", "↩"], label: "Download link")
                KeyHint(keys: ["⇧", "⌘", "K"], label: "Clear")
            }
        }
        .tabKeys(.quickSearch, handleKey)
    }

    private var currentEngine: QuickSearchStore.Engine {
        QuickSearchStore.engines.first { $0.id == settings.searchEngine } ?? QuickSearchStore.engines[0]
    }

    private func submit() {
        guard !store.query.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        store.search(store.query, engine: currentEngine)
        store.query = ""
        Haptics.tap(settings)
        model.close()
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        let modifiers = event.shortcutModifiers
        if modifiers == .command, let digit = event.charactersIgnoringModifiers.flatMap(Int.init), (1...9).contains(digit) {
            let engines = QuickSearchStore.engines
            if digit <= engines.count {
                withAnimation(Motion.animation(.micro, settings)) { settings.searchEngine = engines[digit - 1].id }
                Haptics.tap(settings)
            }
            return true
        }
        if modifiers == .command, event.keyCode == 36 {
            store.download(store.query) { ok in
                activities.show(.status(symbol: ok ? "arrow.down.circle.fill" : "exclamationmark.triangle.fill", text: ok ? "Downloaded" : "Not a link", tint: ok ? .green : .orange), duration: 2)
                if ok { store.query = "" }
            }
            return true
        }
        if modifiers == [.command, .shift], event.charactersIgnoringModifiers?.lowercased() == "k" {
            withAnimation(Motion.animation(.content, settings)) { store.clearRecents() }
            return true
        }
        return false
    }
}

private struct EngineChip: View {
    let engine: QuickSearchStore.Engine
    let number: Int?
    let isSelected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: engine.symbol)
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(engine.color)
                Text(engine.name)
                    .font(.notch(11.5, weight: .semibold))
                    .foregroundStyle(isSelected ? .white : Theme.secondary)
            }
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background {
                Capsule()
                    .fill(isSelected ? engine.color.opacity(0.25) : (hovering ? Theme.cardHover : Theme.card))
                    .overlay(Capsule().strokeBorder(isSelected ? engine.color.opacity(0.7) : .clear, lineWidth: 1))
            }
            .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle(pressedScale: 0.92))
        .onHover { hovering = $0 }
        .help(number.map { "\(engine.name) — ⌘\($0)" } ?? engine.name)
    }
}

private struct RecentRow: View {
    let text: String
    let action: () -> Void
    @Environment(QuickSearchStore.self) private var store
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(Theme.tertiary)
            Text(text)
                .font(.notch(12))
                .foregroundStyle(.white.opacity(0.9))
                .lineLimit(1)
            Spacer(minLength: 2)
            if hovering {
                Button { store.forget(text) } label: {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.tertiary)
                }
                .buttonStyle(PressableStyle())
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 24)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hovering ? Theme.cardHover : .clear))
        .contentShape(Rectangle())
        .onTapGesture(perform: action)
        .trackingHover($hovering)
    }
}
