import AppKit
import SwiftUI

// MARK: - Tools

struct ToolsPane: View {
    @Environment(AppSettings.self) private var settings
    @Environment(PermissionCenter.self) private var permissions

    var body: some View {
        @Bindable var settings = settings
        VStack(alignment: .leading, spacing: 0) {
            SettingsSection(title: "Capture", footer: "Capture Screenshot, Capture Element, Capture Text and recording live in the notch's ⋯ menu. Text is recognised on this Mac.") {
                SettingsRow(title: "Save to", detail: CaptureService.saveFolder.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")) {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([CaptureService.saveFolder]) }
                }
                RowDivider()
                ToggleRow(title: "Add captures to the Shelf", detail: "New screenshots and recordings land on the Shelf, ready to drag.", isOn: $settings.capturesToShelf)
                if permissions.status(.screenRecording) != .granted {
                    RowDivider()
                    let relaunch = permissions.status(.screenRecording) == .needsRelaunch
                    SettingsRow(
                        title: relaunch ? "Screen Recording is allowed" : "Screen Recording is needed",
                        detail: relaunch ? "macOS hands it over when Brim starts again." : "Switch on Brim in Privacy & Security › Screen Recording."
                    ) {
                        Button(relaunch ? "Relaunch Brim" : "Allow") { permissions.request(.screenRecording) }
                    }
                }
            }
            SettingsSection(title: "Cleaning", footer: "Clean Keyboard needs Accessibility so it can hold back key presses. ⌘⎋ always ends it early.") {
                SettingsRow(title: "Clean Keyboard lasts") {
                    Picker("", selection: $settings.cleanKeyboardSeconds) {
                        ForEach([30, 60, 90, 120], id: \.self) { Text("\($0) seconds").tag($0) }
                    }
                    .labelsHidden()
                    .frame(width: 140)
                }
                RowDivider()
                SettingsRow(title: "Clean Screen lasts") {
                    Picker("", selection: $settings.cleanScreenSeconds) {
                        ForEach([30, 60, 90, 120], id: \.self) { Text("\($0) seconds").tag($0) }
                    }
                    .labelsHidden()
                    .frame(width: 140)
                }
            }
        }
    }
}

// MARK: - Home

struct HomePane: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        SettingsSection(title: "Cards", footer: "Up to \(HomeCard.maximumVisible) cards fit on Home. Turn one off to make room for another.") {
            ForEach(Array(settings.homeCardOrder.enumerated()), id: \.element) { index, card in
                if index > 0 { RowDivider() }
                ReorderRow(
                    symbol: card.symbol,
                    title: card.title,
                    detail: card.summary,
                    isOn: Binding(get: { !settings.hiddenHomeCards.contains(card) }, set: { settings.setHomeCard(card, visible: $0) }),
                    canMoveUp: index > 0,
                    canMoveDown: index < settings.homeCardOrder.count - 1,
                    move: { delta in
                        var order = settings.homeCardOrder
                        let target = index + delta
                        guard order.indices.contains(target) else { return }
                        order.swapAt(index, target)
                        withAnimation { settings.homeCardOrder = order }
                    }
                )
            }
        }
    }
}

// MARK: - Gestures & keys

struct GesturesPane: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        VStack(alignment: .leading, spacing: 0) {
            SettingsSection(title: "Trackpad") {
                ToggleRow(title: "Swipe to switch tabs", detail: "Two-finger swipe left or right over the notch header.", isOn: $settings.swipeToSwitchTabs)
                RowDivider()
                ToggleRow(title: "Swipe down to open, up to close", detail: "Two fingers on the notch.", isOn: $settings.scrollToOpen)
            }
            SettingsSection(title: "Keyboard", footer: "Global shortcuts work in every app and don't need Accessibility access. Tab shortcuts work once you've clicked into the open notch.") {
                ToggleRow(title: "⌃⌥N  Open or close the notch", isOn: $settings.toggleHotKeyEnabled)
                RowDivider()
                ToggleRow(title: "⌃⌥V  Clipboard history", isOn: $settings.clipboardHotKeyEnabled)
                RowDivider()
                ToggleRow(title: "⌘1–⌘9  Switch tabs, Esc to close", isOn: $settings.tabShortcuts)
            }
        }
    }
}

// MARK: - Now Playing

struct NowPlayingPane: View {
    @Environment(AppSettings.self) private var settings
    @Environment(NowPlayingService.self) private var nowPlaying

    var body: some View {
        @Bindable var settings = settings
        VStack(alignment: .leading, spacing: 0) {
            SettingsSection(title: "Player") {
                ToggleRow(title: "Mini player on hover", detail: "While music plays, hovering the notch shows artwork, a scrubber and controls.", isOn: $settings.peekOnHover)
                RowDivider()
                ToggleRow(title: "Favourite button", detail: "A heart for the current Apple Music song. macOS asks to let Brim control Music.", isOn: $settings.showFavoriteButton)
            }
            SettingsSection(title: "Lyrics", footer: "Lyrics come from LRCLIB (lrclib.net), a free, open lyrics database. Brim sends only the song's title, artist, album and length, and only while lyrics are on screen. Results are cached on this Mac.") {
                ToggleRow(title: "Synced lyrics", detail: "Lines light up as they're sung; click one to jump to it.", isOn: $settings.syncedLyrics)
                RowDivider()
                SettingsRow(title: "Lyrics cache") {
                    Button("Clear") {
                        let folder = AppInfo.supportDirectory.appendingPathComponent("Lyrics", isDirectory: true)
                        try? FileManager.default.removeItem(at: folder)
                    }
                }
            }
            SettingsSection(title: "On the closed notch") {
                ToggleRow(title: "Album art and equaliser", isOn: $settings.musicActivity)
                RowDivider()
                ToggleRow(title: "Song change banner", isOn: $settings.trackChangePeek)
                RowDivider()
                ToggleRow(title: "Tint with the artwork's colour", isOn: $settings.tintWithArtwork)
                RowDivider()
                ToggleRow(title: "Artwork glow", isOn: $settings.artworkGlow)
            }
            SettingsSection(title: "Source", footer: "Brim reads system-wide Now Playing, so it works with Music, Spotify, browsers and most players.") {
                SettingsRow(title: "Currently reading from") {
                    Text(nowPlaying.providerName.isEmpty ? "Starting…" : nowPlaying.providerName).foregroundStyle(.secondary)
                }
            }
        }
    }
}

// MARK: - Weather & Calendar

struct WeatherCalendarPane: View {
    @Environment(AppSettings.self) private var settings
    @Environment(WeatherService.self) private var weather
    @Environment(CalendarService.self) private var calendar
    @Environment(PermissionCenter.self) private var permissions
    @State private var query = ""
    @State private var results: [WeatherService.Place] = []
    @State private var searchTask: Task<Void, Never>?

    var body: some View {
        @Bindable var settings = settings
        VStack(alignment: .leading, spacing: 0) {
            SettingsSection(title: "Weather", footer: "Forecasts come from Open-Meteo (open-meteo.com), free and without an account. Your location is rounded to about a kilometre before it's sent.") {
                SettingsRow(title: "Location", detail: locationDetail) {
                    Button("Use My Location") { weather.useCurrentLocation() }
                }
                RowDivider()
                VStack(alignment: .leading, spacing: 8) {
                    TextField("Or search for a city", text: $query)
                        .textFieldStyle(.roundedBorder)
                        .onChange(of: query) { _, text in search(text) }
                    ForEach(results) { place in
                        Button {
                            weather.choose(place)
                            query = ""
                            results = []
                        } label: {
                            HStack {
                                Image(systemName: "mappin.circle.fill").foregroundStyle(.secondary)
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(place.name)
                                    Text(place.detail).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(12)
                RowDivider()
                SettingsRow(title: "Units") {
                    Picker("", selection: $settings.weatherUnit) {
                        Text("Celsius").tag(WeatherUnit.celsius)
                        Text("Fahrenheit").tag(WeatherUnit.fahrenheit)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 200)
                    .onChange(of: settings.weatherUnit) { weather.refresh() }
                }
            }
            SettingsSection(title: "Calendar", footer: "Brim only reads your calendars to show what's next. It never changes them.") {
                SettingsRow(title: "Calendar access", detail: calendar.hasAccess ? "Allowed" : "Up Next stays empty until you allow it.") {
                    if calendar.hasAccess {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    } else if calendar.canRequest {
                        Button("Allow") { calendar.requestAccess() }
                    } else {
                        Button("Open Settings") { permissions.openSettings(.calendar) }
                    }
                }
            }
        }
    }

    private var locationDetail: String {
        if settings.weatherUsesCurrentLocation {
            return weather.placeName.isEmpty ? "Your current location" : "Current location · \(weather.placeName)"
        }
        if let place = settings.weatherPlace { return [place.name, place.detail].filter { !$0.isEmpty }.joined(separator: ", ") }
        return "Not set"
    }

    private func search(_ text: String) {
        searchTask?.cancel()
        searchTask = Task {
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            let found = await weather.search(text)
            guard !Task.isCancelled else { return }
            results = found
        }
    }
}

// MARK: - System stats

struct SystemStatsPane: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        SettingsSection(title: "Stats popover", footer: "Stats are sampled only while the popover is open, so they cost nothing the rest of the time. CPU temperature comes from the chip's own sensors.") {
            SettingsRow(title: "Temperature unit") {
                Picker("", selection: $settings.weatherUnit) {
                    Text("Celsius").tag(WeatherUnit.celsius)
                    Text("Fahrenheit").tag(WeatherUnit.fahrenheit)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 200)
            }
        }
    }
}
