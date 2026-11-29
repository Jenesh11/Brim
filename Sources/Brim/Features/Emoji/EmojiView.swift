import AppKit
import Observation
import SwiftUI

/// Every emoji, built from Unicode's own data at runtime (so new ones appear with OS
/// updates), searchable by name, with recents and a skin-tone choice.
@MainActor
@Observable
final class EmojiStore {
    struct Emoji: Identifiable, Hashable {
        let id: String
        let name: String
        let supportsSkinTone: Bool
    }

    enum Category: String, CaseIterable, Identifiable {
        case recent, smileys, people, nature, food, activity, travel, objects, symbols, flags

        var id: String { rawValue }

        var symbol: String {
            switch self {
            case .recent: "clock"
            case .smileys: "face.smiling"
            case .people: "hand.raised"
            case .nature: "leaf"
            case .food: "fork.knife"
            case .activity: "soccerball"
            case .travel: "car"
            case .objects: "lightbulb"
            case .symbols: "heart"
            case .flags: "flag"
            }
        }

        var title: String {
            switch self {
            case .recent: "Frequently Used"
            case .smileys: "Smileys & Emotion"
            case .people: "People & Body"
            case .nature: "Animals & Nature"
            case .food: "Food & Drink"
            case .activity: "Activity"
            case .travel: "Travel & Places"
            case .objects: "Objects"
            case .symbols: "Symbols"
            case .flags: "Flags"
            }
        }

        fileprivate var ranges: [ClosedRange<UInt32>] {
            switch self {
            case .recent, .flags: []
            case .smileys: [0x1F600...0x1F637, 0x1F641...0x1F644, 0x1F910...0x1F917, 0x1F920...0x1F92F, 0x1F970...0x1F97A, 0x1FAE0...0x1FAE9, 0x1F638...0x1F640, 0x1F648...0x1F64A, 0x1F48B...0x1F49F, 0x1F4A2...0x1F4AB]
            case .people: [0x1F44A...0x1F450, 0x1F446...0x1F449, 0x1F918...0x1F91F, 0x1F64B...0x1F64F, 0x1F645...0x1F647, 0x1F466...0x1F487, 0x1F930...0x1F939, 0x1F9B5...0x1F9BB, 0x1F9CD...0x1F9DF, 0x1FAF0...0x1FAF8, 0x1F440...0x1F445, 0x1F9E0...0x1F9E1, 0x1F574...0x1F57A, 0x1F590...0x1F596, 0x270A...0x270D, 0x261D...0x261D]
            case .nature: [0x1F400...0x1F43F, 0x1F980...0x1F9AE, 0x1FAB0...0x1FABF, 0x1F330...0x1F344, 0x1F490...0x1F490, 0x1F4AE...0x1F4AE, 0x1F338...0x1F33C, 0x1FAB4...0x1FABB, 0x1F300...0x1F31F]
            case .food: [0x1F345...0x1F37F, 0x1F950...0x1F96F, 0x1F9C0...0x1F9CB, 0x1FAD0...0x1FADB, 0x1F32D...0x1F32F]
            case .activity: [0x1F380...0x1F393, 0x1F3A0...0x1F3CA, 0x1F3CF...0x1F3D3, 0x1F93A...0x1F94F, 0x1F94C...0x1F94F, 0x1FA80...0x1FA8F, 0x26BD...0x26BE, 0x1F3F8...0x1F3F9]
            case .travel: [0x1F680...0x1F6FF, 0x1F3D4...0x1F3F7, 0x1F5FA...0x1F5FF, 0x26F0...0x26FD, 0x2708...0x2708]
            case .objects: [0x1F4A0...0x1F4FF, 0x1F500...0x1F53D, 0x1F550...0x1F567, 0x1F9E2...0x1F9FF, 0x1FA70...0x1FA7C, 0x1FA90...0x1FAAF, 0x1F3A5...0x1F3A9, 0x231A...0x231B, 0x23F0...0x23F3, 0x1F6CB...0x1F6D2]
            case .symbols: [0x2600...0x27BF, 0x1F170...0x1F251, 0x1F7E0...0x1F7EB, 0x2B50...0x2B55, 0x1F4AF...0x1F4AF, 0x2795...0x27BF, 0x1F51F...0x1F53D]
            }
        }
    }

    static let skinTones = ["", "\u{1F3FB}", "\u{1F3FC}", "\u{1F3FD}", "\u{1F3FE}", "\u{1F3FF}"]

    private(set) var recents: [String] = Prefs.value("emojiRecents", [String]())
    @ObservationIgnored private var cache: [Category: [Emoji]] = [:]
    @ObservationIgnored private var all: [Emoji] = []

    func emojis(in category: Category) -> [Emoji] {
        if category == .recent {
            return recents.map { Emoji(id: $0, name: "", supportsSkinTone: false) }
        }
        if let cached = cache[category] { return cached }
        buildIfNeeded()
        return cache[category] ?? []
    }

    func search(_ query: String) -> [Emoji] {
        buildIfNeeded()
        let terms = query.lowercased().split(separator: " ").map(String.init)
        guard !terms.isEmpty else { return [] }
        return all.filter { emoji in terms.allSatisfy { emoji.name.contains($0) } }.prefix(160).map { $0 }
    }

    func use(_ emoji: String) {
        recents.removeAll { $0 == emoji }
        recents.insert(emoji, at: 0)
        recents = Array(recents.prefix(30))
        Prefs.set(recents, "emojiRecents")
    }

    private func buildIfNeeded() {
        guard all.isEmpty else { return }
        var seen = Set<UInt32>()
        let excluded: ClosedRange<UInt32> = 0x1F3FB...0x1F3FF
        for category in Category.allCases where !category.ranges.isEmpty {
            var list: [Emoji] = []
            for range in category.ranges {
                for value in range where !seen.contains(value) && !excluded.contains(value) {
                    guard let scalar = Unicode.Scalar(value), scalar.properties.isEmojiPresentation || (scalar.properties.isEmoji && value > 0x2000 && value < 0x3000) else { continue }
                    seen.insert(value)
                    let text = scalar.properties.isEmojiPresentation ? String(scalar) : String(scalar) + "\u{FE0F}"
                    let name = (scalar.properties.name ?? "").lowercased()
                    list.append(Emoji(id: text, name: name, supportsSkinTone: scalar.properties.isEmojiModifierBase))
                }
            }
            cache[category] = list
            all += list
        }
        // Flags are pairs of regional indicators.
        let flags: [Emoji] = Locale.Region.isoRegions.compactMap { region in
            let code = region.identifier
            guard code.count == 2, code.allSatisfy(\.isLetter) else { return nil }
            let flag = code.uppercased().unicodeScalars.compactMap { Unicode.Scalar(0x1F1E6 + $0.value - 65) }.map(String.init).joined()
            let name = (Locale.current.localizedString(forRegionCode: code) ?? code).lowercased()
            return Emoji(id: flag, name: "flag " + name, supportsSkinTone: false)
        }
        .sorted { $0.name < $1.name }
        cache[.flags] = flags
        all += flags
    }
}

struct EmojiView: View {
    @Environment(EmojiStore.self) private var store
    @Environment(AppSettings.self) private var settings
    @Environment(ActivityCenter.self) private var activities
    @Environment(DemoBus.self) private var demo

    @State private var query = ""
    @State private var category: EmojiStore.Category = .smileys
    @State private var copied: String?
    @State private var hovered: EmojiStore.Emoji?
    @State private var needsAccess = !TextInserter.canType

    private let columns = [GridItem(.adaptive(minimum: 38, maximum: 44), spacing: 4)]

    var body: some View {
        VStack(spacing: 8) {
            NotchField(symbol: "magnifyingglass", placeholder: "Search emoji", text: $query, font: .notch(13), height: 30, onSubmit: {
                if let first = visible.first { pick(first) }
            }) {
                SkinTonePicker()
            }
            if needsAccess {
                HStack(spacing: 7) {
                    Image(systemName: "keyboard.badge.ellipsis").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.yellow)
                    Text("Emoji are copied. Allow Accessibility and Brim types them right where you're writing.")
                        .font(.notch(11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.85))
                    Spacer()
                    Button("Allow") {
                        TextInserter.askForPermission()
                    }
                    .buttonStyle(PressableStyle(pressedScale: 0.92))
                    .font(.notch(10.5, weight: .bold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 9)
                    .frame(height: 20)
                    .background(Capsule().fill(Theme.yellow))
                }
                .padding(.horizontal, 10)
                .frame(height: 26)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.yellow.opacity(0.12)))
                .transition(.opacity)
            }
            ZStack {
                ScrollViewReader { _ in
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVGrid(columns: columns, spacing: 2) {
                            ForEach(visible) { emoji in
                                EmojiCell(text: render(emoji), isCopied: copied == render(emoji)) {
                                    pick(emoji)
                                }
                                .onHover { if $0 { hovered = emoji } }
                            }
                        }
                        .padding(.bottom, 2)
                    }
                    .id(query.isEmpty ? category.rawValue : "search")
                }
                if visible.isEmpty {
                    NotchEmptyState(symbol: category == .recent ? "clock" : "magnifyingglass", title: category == .recent && query.isEmpty ? "No recent emoji" : "No emoji found")
                }
            }
            HStack(spacing: 2) {
                ForEach(EmojiStore.Category.allCases) { item in
                    Button {
                        query = ""
                        withAnimation(Motion.animation(.micro, settings)) { category = item }
                    } label: {
                        Image(systemName: item.symbol)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(category == item && query.isEmpty ? .white : Theme.tertiary)
                            .frame(width: 26, height: 22)
                            .background(Capsule().fill(category == item && query.isEmpty ? Color.white.opacity(0.14) : .clear))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(PressableStyle(pressedScale: 0.88))
                    .help(item.title)
                }
                Spacer()
                Text(hovered?.name.capitalized ?? (query.isEmpty ? category.title : "\(visible.count) results"))
                    .font(.notch(10.5, weight: .medium))
                    .foregroundStyle(Theme.tertiary)
                    .lineLimit(1)
                Button {
                    NSApp.orderFrontCharacterPalette(nil)
                } label: {
                    Image(systemName: "keyboard")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.tertiary)
                        .frame(width: 26, height: 22)
                }
                .buttonStyle(PressableStyle())
                .help("Open the Character Viewer")
            }
        }
        .onAppear { needsAccess = !TextInserter.canType }
        .onChange(of: demo.emojiQuery) { _, text in if let text { query = text } }
    }

    private var visible: [EmojiStore.Emoji] {
        query.trimmingCharacters(in: .whitespaces).isEmpty ? store.emojis(in: category) : store.search(query)
    }

    private func render(_ emoji: EmojiStore.Emoji) -> String {
        guard emoji.supportsSkinTone, settings.emojiSkinTone > 0, settings.emojiSkinTone < EmojiStore.skinTones.count else { return emoji.id }
        return emoji.id + EmojiStore.skinTones[settings.emojiSkinTone]
    }

    /// Types the emoji into the text box you were writing in (or copies it, without
    /// Accessibility permission). Return in the search field picks the first result.
    private func pick(_ emoji: EmojiStore.Emoji) {
        let text = render(emoji)
        store.use(text)
        copied = text
        Haptics.tap(settings)
        let outcome = TextInserter.insert(text)
        withAnimation(Motion.animation(.content, settings)) { needsAccess = outcome == .copied }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { if copied == text { copied = nil } }
    }
}

private struct EmojiCell: View {
    let text: String
    let isCopied: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(text)
                .font(.system(size: 24))
                .frame(width: 38, height: 36)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(isCopied ? Theme.green.opacity(0.3) : (hovering ? Theme.cardHover : .clear)))
                .scaleEffect(hovering ? 1.18 : 1)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(pressedScale: 0.8))
        .onHover { hovering = $0 }
        .animation(.spring(response: 0.22, dampingFraction: 0.6), value: hovering)
        .help("Copy \(text)")
    }
}

private struct SkinTonePicker: View {
    @Environment(AppSettings.self) private var settings
    @State private var open = false

    var body: some View {
        HStack(spacing: 1) {
            if open {
                ForEach(0..<EmojiStore.skinTones.count, id: \.self) { index in
                    Button {
                        settings.emojiSkinTone = index
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { open = false }
                    } label: {
                        Text("✋" + EmojiStore.skinTones[index]).font(.system(size: 15))
                    }
                    .buttonStyle(PressableStyle())
                    .transition(.scale.combined(with: .opacity))
                }
            } else {
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { open = true }
                } label: {
                    Text("✋" + EmojiStore.skinTones[min(settings.emojiSkinTone, EmojiStore.skinTones.count - 1)]).font(.system(size: 15))
                }
                .buttonStyle(PressableStyle())
                .help("Skin tone")
            }
        }
    }
}
