import CryptoKit
import Foundation

/// One remembered copy.
public struct ClipboardEntry: Codable, Identifiable, Hashable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case text
        case link
        case color
        case image
        case file
    }

    public var id: UUID
    public var kind: Kind
    /// Text for text, links and colours; newline-separated paths for files.
    public var text: String?
    /// File name of the stored PNG for image entries, relative to the image folder.
    public var imageFileName: String?
    public var filePaths: [String]?
    public var sourceBundleID: String?
    public var sourceAppName: String?
    public var createdAt: Date
    public var isPinned: Bool
    public var contentHash: String

    public init(
        id: UUID = UUID(),
        kind: Kind,
        text: String? = nil,
        imageFileName: String? = nil,
        filePaths: [String]? = nil,
        sourceBundleID: String? = nil,
        sourceAppName: String? = nil,
        createdAt: Date = Date(),
        isPinned: Bool = false,
        contentHash: String
    ) {
        self.id = id
        self.kind = kind
        self.text = text
        self.imageFileName = imageFileName
        self.filePaths = filePaths
        self.sourceBundleID = sourceBundleID
        self.sourceAppName = sourceAppName
        self.createdAt = createdAt
        self.isPinned = isPinned
        self.contentHash = contentHash
    }

    /// A single-paragraph preview suitable for a card.
    public var previewText: String {
        switch kind {
        case .image:
            return "Image"
        case .file:
            let names = (filePaths ?? []).map { ($0 as NSString).lastPathComponent }
            if names.count > 1 { return "\(names[0]) + \(names.count - 1) more" }
            return names.first ?? "File"
        case .text, .link, .color:
            return (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    /// Whether the entry matches a free-text search.
    public func matches(_ query: String) -> Bool {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return true }
        let haystacks = [text, sourceAppName, filePaths?.joined(separator: " ")].compactMap { $0 }
        return haystacks.contains { $0.localizedCaseInsensitiveContains(needle) }
    }
}

public enum ClipboardFilter: String, CaseIterable, Sendable {
    case all
    case pinned
    case text
    case links
    case images
    case files

    public func includes(_ entry: ClipboardEntry) -> Bool {
        switch self {
        case .all: true
        case .pinned: entry.isPinned
        case .text: entry.kind == .text || entry.kind == .color
        case .links: entry.kind == .link
        case .images: entry.kind == .image
        case .files: entry.kind == .file
        }
    }
}

/// An ordered, size-limited history of copies. Newest first; pinned entries never age out.
public struct ClipboardHistory: Codable, Equatable, Sendable {
    public private(set) var entries: [ClipboardEntry]
    public private(set) var limit: Int

    public init(entries: [ClipboardEntry] = [], limit: Int = 100) {
        self.entries = entries
        self.limit = max(1, limit)
    }

    public func contains(hash: String) -> Bool {
        entries.contains { $0.contentHash == hash }
    }

    /// Moves an existing entry with this content to the top. Returns false when there is none.
    @discardableResult
    public mutating func promote(hash: String, at date: Date, sourceBundleID: String? = nil, sourceAppName: String? = nil) -> Bool {
        guard let index = entries.firstIndex(where: { $0.contentHash == hash }) else { return false }
        var entry = entries.remove(at: index)
        entry.createdAt = date
        if let sourceBundleID { entry.sourceBundleID = sourceBundleID }
        if let sourceAppName { entry.sourceAppName = sourceAppName }
        entries.insert(entry, at: 0)
        return true
    }

    /// Adds a new entry at the top and returns any entries dropped to respect the limit.
    /// Content already in the history is promoted instead, and the duplicate is returned
    /// in the dropped list so the caller can discard its stored image.
    @discardableResult
    public mutating func insert(_ entry: ClipboardEntry) -> [ClipboardEntry] {
        if promote(hash: entry.contentHash, at: entry.createdAt, sourceBundleID: entry.sourceBundleID, sourceAppName: entry.sourceAppName) {
            return [entry]
        }
        entries.insert(entry, at: 0)
        return trim()
    }

    @discardableResult
    public mutating func setLimit(_ newLimit: Int) -> [ClipboardEntry] {
        limit = max(1, newLimit)
        return trim()
    }

    public mutating func togglePin(id: UUID) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[index].isPinned.toggle()
    }

    @discardableResult
    public mutating func remove(id: UUID) -> ClipboardEntry? {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return nil }
        return entries.remove(at: index)
    }

    /// Removes everything except pinned entries and returns what was removed.
    @discardableResult
    public mutating func clearUnpinned() -> [ClipboardEntry] {
        let removed = entries.filter { !$0.isPinned }
        entries.removeAll { !$0.isPinned }
        return removed
    }

    public func filtered(_ filter: ClipboardFilter, query: String = "") -> [ClipboardEntry] {
        entries.filter { filter.includes($0) && $0.matches(query) }
    }

    private mutating func trim() -> [ClipboardEntry] {
        var removed: [ClipboardEntry] = []
        var unpinned = entries.filter { !$0.isPinned }.count
        var index = entries.count - 1
        while unpinned > limit, index >= 0 {
            if !entries[index].isPinned {
                removed.append(entries.remove(at: index))
                unpinned -= 1
            }
            index -= 1
        }
        return removed
    }
}

/// Decides what kind of thing a copied string is.
public enum ClipboardClassifier {
    public static func kind(for text: String) -> ClipboardEntry.Kind {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if hexColor(trimmed) != nil { return .color }
        if isLink(trimmed) { return .link }
        return .text
    }

    public static func isLink(_ string: String) -> Bool {
        guard !string.isEmpty, !string.contains(where: \.isWhitespace),
              let url = URL(string: string), let scheme = url.scheme?.lowercased()
        else { return false }
        switch scheme {
        case "http", "https", "ftp": return url.host?.contains(".") == true || url.host == "localhost"
        case "mailto": return string.count > 7
        default: return false
        }
    }

    /// Parses `#RGB`, `#RGBA`, `#RRGGBB` or `#RRGGBBAA` into components from 0 to 1.
    public static func hexColor(_ string: String) -> (red: Double, green: Double, blue: Double, alpha: Double)? {
        guard string.hasPrefix("#") else { return nil }
        var hex = String(string.dropFirst())
        guard [3, 4, 6, 8].contains(hex.count), hex.allSatisfy(\.isHexDigit) else { return nil }
        if hex.count <= 4 { hex = hex.map { "\($0)\($0)" }.joined() }
        if hex.count == 6 { hex += "FF" }
        guard let value = UInt64(hex, radix: 16) else { return nil }
        return (
            red: Double((value >> 24) & 0xFF) / 255,
            green: Double((value >> 16) & 0xFF) / 255,
            blue: Double((value >> 8) & 0xFF) / 255,
            alpha: Double(value & 0xFF) / 255
        )
    }
}

/// Stable short content hashes used to spot repeated copies.
public enum ContentHasher {
    public static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    public static func hash(_ string: String) -> String {
        hash(Data(string.utf8))
    }
}
