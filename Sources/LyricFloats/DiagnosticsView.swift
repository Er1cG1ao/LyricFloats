import AppKit
import Foundation
import LyricFloatsCore
import SwiftUI

@MainActor
struct DiagnosticsView: View {
    @ObservedObject var model: ProbeModel
    @State private var catalogID = ""
    @State private var pasteMessage: String?
    @FocusState private var songLinkFocused: Bool
    @State private var lyricsPanelState = LyricsPanelState.unspecified
    @State private var showRaw = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if !model.connected, !model.demo {
                    Button("Connect to Music", action: model.connect)
                }
                Button("Refresh", action: model.refresh)
                Button(model.previewVisible ? "Hide Preview" : "Show Preview", action: model.togglePreview)
                Spacer()
                Button("Copy Diagnostics", action: model.copyDiagnostics)
            }
            .padding()
            Divider()
            Form {
                playback
                cache
                parsing
                diagnostics
            }
            .formStyle(.grouped)
        }
        .onChange(of: model.rawTTML) { _, _ in showRaw = false }
    }

    private var playback: some View {
        Section("Playback Information") {
            if model.demo {
                Text("Synthetic demo").foregroundStyle(.secondary)
            } else if model.permissionDenied {
                Text("Allow LyricFloats to control Music in System Settings → Privacy & Security → Automation, then reconnect.")
            } else if !model.connected {
                Text("Connect requests macOS Automation access when Music is running.")
                    .foregroundStyle(.secondary)
            }
            LabeledContent("Music running", value: model.running ? "Yes" : "No")
            LabeledContent("Playback state", value: model.state.rawValue)
            LabeledContent("Title", value: model.track?.title ?? "—")
            LabeledContent("Artist", value: model.track?.artist ?? "—")
            LabeledContent("Album", value: model.track?.album ?? "—")
            LabeledContent("Persistent ID", value: model.track?.id ?? "—")
            LabeledContent("Catalog ID", value: model.track?.catalogID ?? "—")
            LabeledContent("Duration", value: seconds(model.track?.duration))
            LabeledContent("Actual (last sample)", value: seconds(model.actual))
            TimelineView(.animation(minimumInterval: 0.1, paused: model.state != .playing)) { _ in
                LabeledContent("Estimated", value: seconds(model.clock.anchor?.estimated(at: .now)))
                    .monospacedDigit()
            }
            LabeledContent("Drift at sample", value: seconds(model.drift))
            LabeledContent("Last calibration", value: model.lastCalibration.map { $0.formatted(date: .omitted, time: .standard) } ?? "—")
            LabeledContent("Query latency", value: milliseconds(model.latency))
            LabeledContent("Playback samples / mean query", value:
                "\(model.calibrationMetrics.queryCount) / \(milliseconds(model.calibrationMetrics.meanQuery))")
            LabeledContent("Mean absolute drift", value: milliseconds(model.calibrationMetrics.meanAbsoluteDrift))
            Picker("Calibration", selection: $model.calibrationMode) {
                ForEach(CalibrationMode.allCases) { mode in Text(mode.rawValue).tag(mode) }
            }
        }
    }

    private var cache: some View {
        Section("Lyrics Cache Inspection") {
            songLinkInput
            Picker("中文歌词字形", selection: $model.chineseLyricsStyle) {
                ForEach(ChineseLyricsStyle.allCases, id: \.self) { style in
                    Text(style.title).tag(style)
                }
            }
            Picker("Music lyrics panel (manual)", selection: $lyricsPanelState) {
                ForEach(LyricsPanelState.allCases) { state in Text(state.rawValue).tag(state) }
            }
            HStack {
                Button("Inspect Cache") { model.inspectCache(songInput: catalogID, panel: lyricsPanelState) }
                Button("Fetch Current Lyrics", action: model.fetchCurrent).disabled(model.track == nil)
                Button("Use Link for Current Song") {
                    model.useSongLinkForCurrentTrack(catalogID, panel: lyricsPanelState)
                }
                .disabled(model.track == nil || model.demo || CatalogSongID.parse(catalogID) == nil)
                .help("Use the pasted song link to load lyrics for the track playing in Music.")
                if model.cacheWorking { ProgressView().controlSize(.small) }
            }
            let info = model.inspection
            field("Cache directory", model.cache.root.path)
            field("Cache database", model.cache.root.appendingPathComponent("Cache.db").path)
            field("Availability", info?.databaseAvailability ?? "—")
            field("Database readable", info.map { $0.databaseReadable ? "Yes" : "Unavailable" } ?? "—")
            field("Status", info?.status ?? "—")
            field("Detected schema", info.flatMap { $0.schema.isEmpty ? nil : $0.schema.joined(separator: "\n") } ?? "—")
            field("Indexed candidates", info?.indexedCount.map(String.init) ?? "—")
            field("Lyrics keys / syllable keys / all responses", info?.indexCounts.map {
                "\($0.lyricsKeys) / \($0.syllableLyricsKeys) / \($0.responses)"
            } ?? "—")
            field("File opens / bodies checked / catalog responses", info.map {
                "\($0.scannedFiles) / \($0.examinedBodies) / \($0.decodedResponses)"
            } ?? "—")
            field("Search truncated", info.map { $0.searchLimited ? "Yes" : "No" } ?? "—")
            field("Matched track", info?.matchedTrack.map {
                [$0.title, $0.artist, $0.album, $0.catalogID].compactMap { $0 }.joined(separator: " · ")
            } ?? "—")
            field("Match evidence", info?.matchReason ?? "—")
            if let candidates = info?.candidates, !candidates.isEmpty {
                DisclosureGroup("Decoded song candidates") {
                    ForEach(candidates.indices, id: \.self) { index in
                        let item = candidates[index]
                        let details = [item.track.artist, item.track.album, item.track.catalogID].compactMap { $0 }
                        let verdict = item.differingFields.isEmpty
                            ? "Matches lookup" : "Different: " + item.differingFields.joined(separator: ", ")
                        field(item.track.title, (details + [verdict, item.hasTTML ? "TTML present" : "No supported TTML"])
                            .joined(separator: " · "))
                    }
                }
            }
            field("Current lyrics source", model.document?.source.rawValue ?? "—")
            field("Cached lyrics locale", info?.lyricsLocale ?? "—")
            field("Last lookup", info?.lookupStatus ?? "—")
            field("Retrieval / parsing", info.map { "\(milliseconds($0.elapsed)) / \(milliseconds($0.parseElapsed))" } ?? "—")
            field("TTML availability", info?.parseStatus ?? (model.rawTTML == nil ? "—" : "Local TTML in memory"))
        }
    }

    private var songLinkInput: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Apple Music song link or catalog ID")
            HStack {
                TextField("Apple Music song link or catalog ID", text: $catalogID,
                          prompt: Text("Paste a song link or enter its numeric ID"))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .focused($songLinkFocused)
                    .onChange(of: catalogID) { _, _ in pasteMessage = nil }
                Button("Paste Link", action: pasteSongLink)
            }
            Text(verbatim: pasteMessage ?? songLinkMessage)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var songLinkMessage: String {
        if catalogID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "In Music, open the song’s menu and choose Share → Copy Link."
        }
        guard CatalogSongID.parse(catalogID) != nil else {
            return "Use a link to a specific Apple Music song, or enter its numeric catalog ID."
        }
        if model.demo { return "Open the Probe in Music mode to use this link." }
        guard let track = model.track else { return "Play a song and connect the Probe to Music." }
        return "Use Link for Current Song will apply this link to \(track.title)."
    }

    private func pasteSongLink() {
        let pasteboard = NSPasteboard.general
        let items = [pasteboard.string(forType: .URL), pasteboard.string(forType: .string)]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if let text = items.first(where: { CatalogSongID.parse($0) != nil }) ?? items.first {
            pasteMessage = nil
            catalogID = text
        } else {
            pasteMessage = "Clipboard has no text or link. Copy the song link from Music first."
        }
        songLinkFocused = true
    }

    private var parsing: some View {
        Section("TTML Inspection") {
            let parsed = model.document?.parsed
            field("Parsed lyric lines", parsed.map { String($0.lines.count) } ?? "—")
            field("Timed segments", model.segmentCount.map(String.init) ?? "—")
            field("Timing precision", parsed?.timingPrecision.rawValue ?? "—")
            TimelineView(.animation(minimumInterval: 0.1, paused: model.state != .playing)) { _ in
                let time = model.clock.anchor?.estimated(at: .now) ?? 0
                let frame = model.timeline?.frame(at: time)
                let segment = frame?.segment(at: time)
                VStack(alignment: .leading, spacing: 5) {
                    field("Current lyric line", frame?.current?.text ?? model.timeline?.firstUntimed?.text ?? "—")
                    field("Current lyric segment", segment?.text ?? "—")
                    field("Segment start", seconds(segment?.startTime))
                    field("Segment end", seconds(segment?.endTime))
                    field("Segment progress", segment.map { $0.progress(at: time).formatted(.percent.precision(.fractionLength(0))) } ?? "—")
                    field("Next lyric line", frame?.next?.text ?? "—")
                }
                .monospacedDigit()
            }
            field("Parser warnings", parsed.map { $0.warnings.isEmpty ? "None" : $0.warnings.joined(separator: "\n") } ?? "—")
            if let raw = model.rawTTML {
                DisclosureGroup("Raw TTML · local inspection", isExpanded: $showRaw) {
                    if showRaw {
                        ScrollView([.horizontal, .vertical]) {
                            Text(verbatim: raw)
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                                .padding(6)
                        }
                        .frame(height: 220)
                    }
                }
            }
        }
    }

    private var diagnostics: some View {
        Section("Diagnostics") {
            if model.logs.isEmpty {
                Text("No diagnostics yet").foregroundStyle(.secondary)
            }
            ForEach(model.logs.reversed()) { entry in
                HStack(alignment: .firstTextBaseline) {
                    Text(entry.at.formatted(.dateTime.hour().minute().second().secondFraction(.fractional(3))))
                        .monospacedDigit()
                    Text(entry.category).foregroundStyle(.secondary)
                    Text(verbatim: entry.message).textSelection(.enabled)
                }
                .font(.caption)
            }
        }
    }

    private func field(_ name: String, _ value: String) -> some View {
        LabeledContent(name) {
            Text(verbatim: value).textSelection(.enabled)
        }
    }
}

private func seconds(_ interval: TimeInterval?) -> String {
    interval.map { String(format: "%.3f s", $0) } ?? "—"
}

private func milliseconds(_ interval: TimeInterval?) -> String {
    interval.map { String(format: "%.1f ms", $0 * 1000) } ?? "—"
}
