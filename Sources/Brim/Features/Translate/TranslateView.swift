import AppKit
import SwiftUI
import Translation

/// Translation with two engines: Online (instant, every language, nothing to download;
/// the text goes to Google) and On This Mac (Apple's on-device models, private, but each
/// language downloads once). Online is the default.
struct TranslateView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(NotchModel.self) private var model
    @Environment(DemoBus.self) private var demo

    @State private var input = ""
    @State private var output = ""
    @State private var detected: String?
    @State private var isTranslating = false
    @State private var failure: String?
    @State private var copied = false
    @State private var deviceRequest: TranslateRequest?
    @FocusState private var focused: Bool

    private var isOnline: Bool { settings.translateEngine != "device" }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                languageMenu(selection: settings.translateSource.isEmpty ? nil : settings.translateSource, includeDetect: true) {
                    settings.translateSource = $0 ?? ""
                }
                Button(action: swap) {
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Theme.secondary)
                        .frame(width: 26, height: 22)
                        .background(Capsule().fill(Theme.card))
                }
                .buttonStyle(PressableStyle())
                .help("Swap languages")
                languageMenu(selection: settings.translateTarget, includeDetect: false) {
                    settings.translateTarget = $0 ?? "en"
                }
                Spacer()
                NotchChips(
                    options: [("online", "Online"), ("device", "On This Mac")],
                    selection: Binding(get: { isOnline ? "online" : "device" }, set: { settings.translateEngine = $0; run() }),
                    font: .notch(10.5, weight: .semibold)
                )
            }
            HStack(spacing: 5) {
                Image(systemName: isOnline ? "globe" : "lock.fill").font(.system(size: 9, weight: .bold))
                Text(isOnline ? "Text is sent to Google for translation. No downloads needed." : "Translated on this Mac by Apple. Each language downloads once.")
                    .font(.notch(10))
            }
            .foregroundStyle(Theme.tertiary)

            HStack(spacing: 10) {
                pane {
                    ZStack(alignment: .topLeading) {
                        if input.isEmpty {
                            Text("Type or paste text…").font(.notch(13)).foregroundStyle(Theme.tertiary).padding(.leading, 5).allowsHitTesting(false)
                        }
                        TextEditor(text: $input)
                            .font(.notch(13))
                            .foregroundStyle(.white)
                            .scrollContentBackground(.hidden)
                            .focused($focused)
                    }
                } footer: {
                    Button {
                        if let text = NSPasteboard.general.string(forType: .string) { input = text }
                    } label: {
                        Label("Paste", systemImage: "doc.on.clipboard").font(.notch(10.5, weight: .semibold))
                    }
                    .buttonStyle(PressableStyle(pressedScale: 0.94))
                    .foregroundStyle(Theme.secondary)
                    Spacer()
                    if !input.isEmpty {
                        Button {
                            input = ""
                            output = ""
                            failure = nil
                        } label: {
                            Image(systemName: "xmark.circle.fill").font(.system(size: 11))
                        }
                        .buttonStyle(PressableStyle())
                        .foregroundStyle(Theme.tertiary)
                    }
                }
                pane {
                    ScrollView(.vertical, showsIndicators: false) {
                        Text(output.isEmpty ? (failure ?? (isTranslating ? "Translating…" : "Translation appears here")) : output)
                            .font(.notch(13))
                            .foregroundStyle(output.isEmpty ? (failure == nil ? Theme.tertiary : Theme.orange) : .white)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.leading, 5)
                            .animation(.easeOut(duration: 0.2), value: output)
                    }
                } footer: {
                    if let detected, settings.translateSource.isEmpty {
                        Text("Detected \(Self.name(of: detected))")
                            .font(.notch(10))
                            .foregroundStyle(Theme.tertiary)
                    }
                    if !isOnline, failure != nil {
                        Button("Use Online") { settings.translateEngine = "online"; run() }
                            .buttonStyle(PressableStyle(pressedScale: 0.94))
                            .font(.notch(10.5, weight: .bold))
                            .foregroundStyle(Theme.accent)
                    }
                    Spacer()
                    if !output.isEmpty {
                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(output, forType: .string)
                            copied = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { copied = false }
                        } label: {
                            Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc").font(.notch(10.5, weight: .semibold))
                        }
                        .buttonStyle(PressableStyle(pressedScale: 0.94))
                        .foregroundStyle(copied ? Theme.green : Theme.secondary)
                    }
                }
            }
        }
        .background {
            if #available(macOS 15, *) {
                DeviceTranslator(request: deviceRequest) { result in
                    apply(result)
                }
            }
        }
        .task(id: "\(input)|\(settings.translateSource)|\(settings.translateTarget)|\(settings.translateEngine)") {
            try? await Task.sleep(nanoseconds: 380_000_000)
            guard !Task.isCancelled else { return }
            run()
        }
        .onAppear { focusEditor() }
        .onChange(of: demo.translateInput) { _, text in if let text { input = text } }
        .onChange(of: model.focusRequest) { _, _ in focusEditor() }
    }

    private func focusEditor() {
        focused = false
        DispatchQueue.main.async { focused = true }
    }

    // MARK: Translating

    private func run() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            output = ""
            failure = nil
            return
        }
        let source = settings.translateSource.isEmpty ? nil : settings.translateSource
        let target = settings.translateTarget
        isTranslating = true
        failure = nil
        if isOnline {
            Task {
                do {
                    let result = try await OnlineTranslator.translate(text, from: source, to: target)
                    // Ignore answers for text that has since changed.
                    guard text == input.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
                    apply(.success(result))
                } catch {
                    apply(.failure(error))
                }
            }
        } else if #available(macOS 15, *) {
            deviceRequest = TranslateRequest(text: text, source: source.map(Self.appleIdentifier), target: Self.appleIdentifier(target))
        } else {
            apply(.failure(TranslateError.deviceUnavailable))
        }
    }

    private func apply(_ result: Result<(text: String, detected: String?), Error>) {
        isTranslating = false
        switch result {
        case .success(let value):
            output = value.text
            detected = value.detected
            failure = nil
        case .failure(let error):
            output = ""
            if isOnline {
                failure = "Couldn't reach the translator — check your connection."
            } else if (error as? TranslateError) == .deviceUnavailable {
                failure = "On-device translation needs macOS 15."
            } else {
                failure = "This language isn't on your Mac yet. Download it in System Settings › General › Language & Region › Translation Languages, or use Online."
            }
        }
    }

    private func swap() {
        let oldTarget = settings.translateTarget
        let oldSource = settings.translateSource.isEmpty ? (detected ?? "") : settings.translateSource
        guard !oldSource.isEmpty else { return }
        settings.translateTarget = oldSource
        settings.translateSource = oldTarget
        if !output.isEmpty { input = output }
    }

    // MARK: Languages

    /// Languages both engines understand, by Google code.
    static let languages = [
        "af", "sq", "am", "ar", "hy", "az", "eu", "be", "bn", "bs", "bg", "ca", "zh-CN", "zh-TW", "hr", "cs", "da", "nl", "en", "eo",
        "et", "fil", "fi", "fr", "gl", "ka", "de", "el", "gu", "ht", "ha", "he", "hi", "hu", "is", "ig", "id", "ga", "it", "ja",
        "jv", "kn", "kk", "km", "ko", "ku", "ky", "lo", "la", "lv", "lt", "lb", "mk", "mg", "ms", "ml", "mt", "mi", "mr", "mn",
        "my", "ne", "no", "or", "ps", "fa", "pl", "pt", "pa", "ro", "ru", "sm", "gd", "sr", "sn", "sd", "si", "sk", "sl", "so",
        "es", "su", "sw", "sv", "tg", "ta", "tt", "te", "th", "tr", "tk", "uk", "ur", "ug", "uz", "vi", "cy", "xh", "yi", "yo", "zu",
    ]

    static func name(of code: String) -> String {
        Locale.current.localizedString(forIdentifier: appleIdentifier(code)) ?? code
    }

    /// Apple's identifier for a Google language code.
    static func appleIdentifier(_ code: String) -> String {
        switch code {
        case "zh-CN": "zh-Hans"
        case "zh-TW": "zh-Hant"
        case "iw": "he"
        default: code
        }
    }

    private func languageMenu(selection: String?, includeDetect: Bool, choose: @escaping (String?) -> Void) -> some View {
        let sorted = Self.languages.sorted { Self.name(of: $0) < Self.name(of: $1) }
        return Menu {
            if includeDetect {
                Button("Detect Language") { choose(nil) }
                Divider()
            }
            ForEach(sorted, id: \.self) { code in
                Button(Self.name(of: code)) { choose(code) }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "chevron.down").font(.system(size: 8.5, weight: .bold))
                Text(selection.map(Self.name(of:)) ?? "Detect").font(.notch(12, weight: .semibold))
            }
            .foregroundStyle(.white)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    private func pane<Content: View, Footer: View>(@ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            content().frame(maxHeight: .infinity, alignment: .top)
            HStack(spacing: 6) { footer() }.frame(height: 16)
        }
        .padding(9)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Theme.card).overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Theme.cardStroke)))
    }
}

enum TranslateError: Error, Equatable {
    case deviceUnavailable
    case badResponse
}

struct TranslateRequest: Equatable {
    let id = UUID()
    let text: String
    let source: String?
    let target: String
}

/// Google's public translation endpoint, as used by browser extensions.
enum OnlineTranslator {
    static func translate(_ text: String, from source: String?, to target: String) async throws -> (text: String, detected: String?) {
        var components = URLComponents(string: "https://translate.googleapis.com/translate_a/single")!
        components.queryItems = [
            URLQueryItem(name: "client", value: "gtx"),
            URLQueryItem(name: "sl", value: source ?? "auto"),
            URLQueryItem(name: "tl", value: target),
            URLQueryItem(name: "dt", value: "t"),
        ]
        var request = URLRequest(url: components.url!, timeoutInterval: 12)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded;charset=utf-8", forHTTPHeaderField: "Content-Type")
        var body = CharacterSet.alphanumerics
        body.insert(charactersIn: "-._~")
        request.httpBody = Data(("q=" + (text.addingPercentEncoding(withAllowedCharacters: body) ?? "")).utf8)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try JSONSerialization.jsonObject(with: data) as? [Any],
              let segments = json.first as? [Any]
        else { throw TranslateError.badResponse }
        let translated = segments.compactMap { ($0 as? [Any])?.first as? String }.joined()
        guard !translated.isEmpty else { throw TranslateError.badResponse }
        let detected = json.count > 2 ? json[2] as? String : nil
        return (translated, detected)
    }
}

/// Runs Apple's on-device translation for requests from the Translate tab.
@available(macOS 15, *)
private struct DeviceTranslator: View {
    let request: TranslateRequest?
    let onResult: (Result<(text: String, detected: String?), Error>) -> Void
    @State private var configuration: TranslationSession.Configuration?

    var body: some View {
        Color.clear
            .frame(width: 1, height: 1)
            .translationTask(configuration) { session in
                guard let request else { return }
                do {
                    let response = try await session.translate(request.text)
                    onResult(.success((response.targetText, response.sourceLanguage.minimalIdentifier)))
                } catch {
                    onResult(.failure(error))
                }
            }
            .onChange(of: request) { _, request in
                guard let request else { return }
                let source = request.source.map { Locale.Language(identifier: $0) }
                let target = Locale.Language(identifier: request.target)
                if configuration == nil || configuration?.source != source || configuration?.target != target {
                    configuration = TranslationSession.Configuration(source: source, target: target)
                } else {
                    configuration?.invalidate()
                }
            }
    }
}
