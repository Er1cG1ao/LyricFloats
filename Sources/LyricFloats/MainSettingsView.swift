import AppKit
import LyricFloatsCore
import SwiftUI

@MainActor
struct MainSettingsView: View {
    private enum Page: String, CaseIterable {
        case general = "General"
        case appearance = "Appearance"
        case matching = "Lyrics Matching"

        var symbol: String {
            switch self {
            case .general: "slider.horizontal.3"
            case .appearance: "textformat"
            case .matching: "magnifyingglass"
            }
        }
    }

    @ObservedObject var model: ProbeModel

    @State private var page: Page = .general
    @State private var editingSongLink = false
    @State private var songLink = ""

    private var language: InterfaceLanguage { model.interfaceLanguage }

    var body: some View {
        VStack(spacing: 0) {
            Text(language.text(page.rawValue))
                .font(.title2.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.top, 12)

            Group {
                switch page {
                case .general: general
                case .appearance: appearance
                case .matching: matching
                }
            }
            .formStyle(.grouped)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            navigationBar
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity)
        }
        .environment(\.locale, language.locale)
        .onChange(of: model.track) {
            songLink = ""
            editingSongLink = false
        }
        .sheet(isPresented: $editingSongLink) {
            songLinkSheet
        }
    }

    private var navigationBar: some View {
        HStack(spacing: 2) {
            ForEach(Page.allCases, id: \.self) { item in
                Button {
                    page = item
                } label: {
                    Label(language.text(item.rawValue), systemImage: item.symbol)
                        .font(.callout.weight(page == item ? .semibold : .medium))
                        .foregroundStyle(page == item ? Color.primary : Color.secondary)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 8)
                        .background {
                            if page == item {
                                Capsule().fill(.primary.opacity(0.09))
                            }
                        }
                        .contentShape(.capsule)
                        .fixedSize()
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(page == item ? .isSelected : [])
            }
        }
        .padding(4)
        .modifier(SettingsNavigationMaterial())
    }

    private var general: some View {
        Form {
            currentSong

            Section(language.text("Desktop Lyrics")) {
                Toggle(language.text("Show desktop lyrics"), isOn: Binding(
                    get: { model.previewVisible }, set: { model.setPreviewVisible($0) }
                ))
                hideDelayPicker(language.text("Hide after pausing"), selection: $model.floatingStyle.pauseHideDelay)
                hideDelayPicker(language.text("Hide after playback ends"), selection: $model.floatingStyle.stopHideDelay)
                Toggle(language.text("Click through lyrics window"), isOn: $model.floatingStyle.clickThrough)
                Text(language.text("Hold ⌘ and drag anywhere in the lyrics window to move it."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Section(language.text("Language")) {
                Picker(language.text("Interface language"), selection: $model.interfaceLanguage) {
                    ForEach(InterfaceLanguage.allCases, id: \.self) { option in
                        Text(language.name(for: option)).tag(option)
                    }
                }
            }
        }
    }

    private var currentSong: some View {
        Section(language.text("Current Song")) {
            if let track = model.track {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: track.title)
                        .font(.headline)
                        .lineLimit(2)
                    Text(verbatim: [track.artist, track.album ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if model.state == .paused {
                    Label(language.text("Paused"), systemImage: "pause.circle")
                        .foregroundStyle(.secondary)
                }
                if model.document == nil, !model.demo {
                    lyricsAvailability
                }
            } else if model.connected, model.running, model.lastCalibration == nil {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(language.text("Connecting to Apple Music…")).foregroundStyle(.secondary)
                }
            } else {
                Text(playbackMessage).foregroundStyle(.secondary)
                if model.running, !model.connected, !model.demo {
                    Button(language.text("Reconnect to Apple Music"), action: model.connect)
                }
            }
        }
    }

    @ViewBuilder
    private var lyricsAvailability: some View {
        if model.cacheWorking {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(language.text("Finding lyrics…")).foregroundStyle(.secondary)
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text(language.text(model.catalogResolvedWithoutLyrics
                    ? "Song version confirmed. No usable local lyrics yet."
                    : "No matching Apple Music lyrics in the local cache."))
                    .foregroundStyle(.secondary)
                HStack {
                    Button(language.text("Try Again"), action: model.fetchCurrent)
                    Button(language.text("Use Song Link")) { editingSongLink = true }
                }
            }
        }
    }

    private var playbackMessage: String {
        if model.permissionDenied {
            return language.text("Allow LyricFloats to access Music in System Settings → Privacy & Security → Automation.")
        }
        if !model.running { return language.text("Open Apple Music and play a song.") }
        if !model.connected { return language.text("LyricFloats could not connect to Apple Music.") }
        return language.text("Waiting for Apple Music to play.")
    }

    private var songLinkSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(language.text("Use a Link for the Current Song")).font(.headline)
            Text(language.text("In the Apple Music song menu, choose Share → Copy Link, then paste it here."))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                TextField(language.text("Apple Music song link"), text: $songLink)
                    .textFieldStyle(.roundedBorder)
                Button(language.text("Paste")) {
                    let pasteboard = NSPasteboard.general
                    if let value = pasteboard.string(forType: .URL) ?? pasteboard.string(forType: .string) {
                        songLink = value
                    }
                }
            }

            if !songLink.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               CatalogSongID.parse(songLink) == nil {
                Text(language.text("Enter a song link or a numeric song ID."))
                    .font(.caption).foregroundStyle(.secondary)
            }

            HStack {
                Spacer()
                Button(language.text("Cancel")) { editingSongLink = false }
                    .keyboardShortcut(.cancelAction)
                Button(language.text("Load Lyrics")) {
                    model.useSongLinkForCurrentTrack(songLink, panel: .unspecified)
                    editingSongLink = false
                }
                .keyboardShortcut(.defaultAction)
                .disabled(model.track == nil || CatalogSongID.parse(songLink) == nil)
            }
        }
        .padding(20)
        .frame(width: 440)
    }

    private var appearance: some View {
        Form {
            Section(language.text("Current Line")) {
                sizeSlider(language.text("Text size"), value: $model.floatingStyle.mainFontSize, range: 14...56)
                ColorPicker(language.text("Sung color"), selection: highlightBinding, supportsOpacity: false)
                opacitySlider(language.text("Sung opacity"), value: $model.floatingStyle.sungOpacity)
                ColorPicker(language.text("Unsung color"), selection: unsungColorBinding, supportsOpacity: false)
                opacitySlider(language.text("Unsung opacity"), value: $model.floatingStyle.unsungOpacity)
            }
            Section(language.text("Next Line")) {
                Toggle(language.text("Show next line"), isOn: $model.floatingStyle.showsNextLine)
                if model.floatingStyle.showsNextLine {
                    sizeSlider(language.text("Next line text size"),
                               value: $model.floatingStyle.nextFontSize, range: 10...48)
                    sizeSlider(language.text("Distance from current line"),
                               value: $model.floatingStyle.nextLineDistance, range: 24...140)
                    Toggle(language.text("Blur next line"), isOn: $model.floatingStyle.blurNextLine)
                }
            }
            Section(language.text("Background")) {
                Toggle(language.text("Liquid Glass background"), isOn: $model.floatingStyle.glassBackground)
            }
        }
    }

    private var matching: some View {
        Form {
            Section(language.text("Apple Music")) {
                Toggle(language.text("Look up Apple song IDs automatically"), isOn: $model.allowCatalogLookup)
                Text(language.text("If local matching fails, LyricFloats sends the title and artist to Apple to identify the song version. Lyrics come from the local cache."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Section(language.text("Chinese Lyrics")) {
                Picker(language.text("Chinese lyrics script"), selection: $model.chineseLyricsStyle) {
                    ForEach(ChineseLyricsStyle.allCases, id: \.self) { style in
                        Text(language.name(for: style)).tag(style)
                    }
                }
            }
        }
    }

    private func hideDelayPicker(_ label: String, selection: Binding<LyricsHideDelay>) -> some View {
        Picker(label, selection: selection) {
            ForEach(LyricsHideDelay.allCases, id: \.self) { delay in
                Text(hideDelayTitle(delay)).tag(delay)
            }
        }
    }

    private func hideDelayTitle(_ delay: LyricsHideDelay) -> String {
        switch delay {
        case .immediately: language.text("Immediately")
        case .never: language.text("Never")
        default:
            String(format: language.text("After %d seconds"), locale: language.locale, delay.rawValue)
        }
    }

    private func sizeSlider(_ label: String, value: Binding<Double>,
                            range: ClosedRange<Double>) -> some View {
        LabeledContent(label) {
            HStack {
                Slider(value: value, in: range, step: 1) { Text(label) }
                    .labelsHidden()
                Text("\(Int(value.wrappedValue)) pt").monospacedDigit().frame(width: 42, alignment: .trailing)
            }
            .frame(width: 220)
        }
    }

    private func opacitySlider(_ label: String, value: Binding<Double>) -> some View {
        LabeledContent(label) {
            HStack {
                Slider(value: value, in: 0...1, step: 0.01) { Text(label) }
                    .labelsHidden()
                Text(value.wrappedValue.formatted(.percent.precision(.fractionLength(0)).locale(language.locale)))
                    .monospacedDigit().frame(width: 42, alignment: .trailing)
            }
            .frame(width: 220)
        }
    }

    private var unsungColorBinding: Binding<Color> {
        Binding(get: { model.floatingStyle.mainColor.color },
                set: { if let rgb = LyricsRGB(color: $0) { model.floatingStyle.mainColor = rgb } })
    }

    private var highlightBinding: Binding<Color> {
        Binding(get: { model.floatingStyle.highlightColor?.color ?? .accentColor },
                set: { if let rgb = LyricsRGB(color: $0) { model.floatingStyle.highlightColor = rgb } })
    }
}

private struct SettingsNavigationMaterial: ViewModifier {
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            content.glassEffect(.regular, in: Capsule())
        } else {
            fallback(content)
        }
        #else
        fallback(content)
        #endif
    }

    private func fallback(_ content: Content) -> some View {
        content.background(.regularMaterial, in: Capsule())
    }
}

extension LyricsRGB {
    @MainActor
    init?(color: Color) {
        guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        self.init(red: rgb.redComponent, green: rgb.greenComponent, blue: rgb.blueComponent)
    }

    var color: Color {
        Color(.sRGB, red: red, green: green, blue: blue, opacity: 1)
    }
}
