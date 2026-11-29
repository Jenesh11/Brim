import Observation

/// Lets the demo type into fields that belong to a view (Translate, Emoji search).
@MainActor
@Observable
final class DemoBus {
    var translateInput: String?
    var emojiQuery: String?
}
