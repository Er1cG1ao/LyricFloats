import AppKit
import Foundation
import LyricFloatsCore
import OSLog
import SwiftUI

struct StoppedLyricsPreview {
    let frame: LyricsTimeline.Preview
    let position: TimeInterval
    let trackDuration: TimeInterval?
}

enum CalibrationMode: String, CaseIterable, Identifiable {
    case polling = "250 ms polling"
    case events1 = "Events + 1 s"
    case events2 = "Events + 2 s"

    var id: Self { self }

    var interval: Duration {
        switch self {
        case .polling: .milliseconds(250)
        case .events1: .seconds(1)
        case .events2: .seconds(2)
        }
    }
}

enum LyricsPanelState: String, CaseIterable, Identifiable {
    case unspecified = "Unspecified"
    case closed = "Closed"
    case open = "Open"

    var id: Self { self }
}

@MainActor
final class ProbeModel: ObservableObject {
    struct LogEntry: Identifiable, Encodable {
        let id = UUID()
        let at = Date()
        let category: String
        let message: String
    }

    struct CalibrationMetrics: Encodable {
        private(set) var queryCount = 0
        private(set) var comparableSamples = 0
        private(set) var longestQuery: Double = 0
        private(set) var largestDrift: Double = 0
        private var totalQueryTime: Double = 0
        private var totalAbsoluteDrift: Double = 0

        var meanQuery: Double? { queryCount > 0 ? totalQueryTime / Double(queryCount) : nil }
        var meanAbsoluteDrift: Double? { comparableSamples > 0 ? totalAbsoluteDrift / Double(comparableSamples) : nil }

        mutating func record(latency: Double, drift: Double?) {
            queryCount += 1
            totalQueryTime += latency
            longestQuery = max(longestQuery, latency)
            if let drift {
                comparableSamples += 1
                totalAbsoluteDrift += abs(drift)
                largestDrift = max(largestDrift, abs(drift))
            }
        }
    }

    private struct Diagnostics: Encodable {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "development"
        let system = ProcessInfo.processInfo.operatingSystemVersionString
        let exportedAt = Date()
        let demo: Bool
        let connected: Bool
        let running: Bool
        let playbackState: PlaybackState
        let calibrationMode: String
        let track: TrackMetadata?
        let position: Double?
        let estimatedPosition: Double?
        let drift: Double?
        let querySeconds: Double?
        let calibrationMetrics: CalibrationMetrics
        let calibrationAt: Date?
        let cacheStatus: String?
        let schema: [String]
        let indexedCount: Int?
        let cacheIndexCounts: CacheIndexCounts?
        let cacheExaminedBodies: Int?
        let cacheDecodedResponses: Int?
        let cacheCandidates: [CacheCandidateEvidence]
        let cacheLookupStatus: String?
        let searchLimited: Bool?
        let cacheFileReads: Int?
        let match: String?
        let matchedTrack: TrackMetadata?
        let cacheSeconds: Double?
        let cacheAttempts: Int?
        let parseSeconds: Double?
        let parseStatus: String?
        let lyricsLocale: String?
        let chineseLyricsStyle: String
        let timing: String?
        let lyricLineCount: Int?
        let segmentCount: Int?
        let parserWarnings: [String]
        let entries: [LogEntry]
    }

    let demo: Bool
    private let player: any ProbePlaybackProvider
    private let catalogResolver = AppleCatalogIDResolver()
    var cache: AppleMusicCacheProvider { AppleMusicCacheProvider(chineseStyle: chineseLyricsStyle) }

    private enum PreferenceKey {
        static let interfaceLanguage = "interfaceLanguage"
        static let allowCatalogLookup = "allowCatalogLookup"
        static let floatingLyricsStyle = "floatingLyricsStyle"
        static let chineseLyricsStyle = "chineseLyricsStyle"
        static let rememberedCatalogMatches = "rememberedCatalogMatches"
    }
    private let logger = Logger(subsystem: "app.lyricfloats.probe", category: "diagnostics")

    @Published private(set) var running = false
    @Published private(set) var connected = false
    @Published private(set) var permissionDenied = false
    @Published private(set) var state = PlaybackState.unavailable
    @Published private(set) var track: TrackMetadata?
    @Published private(set) var actual: Double?
    @Published private(set) var clock = PlaybackClock()
    @Published private(set) var drift: Double?
    @Published private(set) var latency: TimeInterval?
    @Published private(set) var lastCalibration: Date?
    @Published private(set) var calibrationMetrics = CalibrationMetrics()
    @Published private(set) var inspection: CacheInspection?
    @Published private(set) var document: LyricsDocument?
    @Published private(set) var rawTTML: String?
    @Published private(set) var logs: [LogEntry] = []
    @Published private(set) var cacheWorking = false
    @Published private(set) var catalogResolvedWithoutLyrics = false
    @Published var interfaceLanguage: InterfaceLanguage {
        didSet {
            guard oldValue != interfaceLanguage else { return }
            UserDefaults.standard.set(interfaceLanguage.rawValue, forKey: PreferenceKey.interfaceLanguage)
            panel?.title = interfaceLanguage.text("Desktop Lyrics")
        }
    }
    @Published var allowCatalogLookup = false {
        didSet {
            guard oldValue != allowCatalogLookup else { return }
            UserDefaults.standard.set(allowCatalogLookup, forKey: PreferenceKey.allowCatalogLookup)
            if track != nil, document == nil { fetchCurrent() }
        }
    }
    @Published private(set) var previewVisible = false
    @Published var floatingStyle = FloatingLyricsStyle() {
        didSet {
            guard oldValue != floatingStyle else { return }
            if let data = try? JSONEncoder().encode(floatingStyle) {
                UserDefaults.standard.set(data, forKey: PreferenceKey.floatingLyricsStyle)
            }
            if oldValue.panelHeight != floatingStyle.panelHeight { resizePreview() }
            if oldValue.clickThrough != floatingStyle.clickThrough { synchronizePreviewInput() }
            if oldValue.pauseHideDelay != floatingStyle.pauseHideDelay ||
                oldValue.stopHideDelay != floatingStyle.stopHideDelay {
                reschedulePreviewAutoHide()
            }
        }
    }
    @Published var chineseLyricsStyle: ChineseLyricsStyle {
        didSet {
            guard oldValue != chineseLyricsStyle else { return }
            UserDefaults.standard.set(chineseLyricsStyle.rawValue, forKey: PreferenceKey.chineseLyricsStyle)
            if track != nil { fetchCurrent() }
        }
    }
    @Published var calibrationMode = CalibrationMode.events2 {
        didSet {
            guard oldValue != calibrationMode else { return }
            calibrationMetrics = CalibrationMetrics()
            log("playback", "Calibration mode: \(calibrationMode.rawValue)")
            if started { schedulePolling() }
        }
    }

    private(set) var timeline: LyricsTimeline?
    private(set) var stoppedPreview: StoppedLyricsPreview?
    private var inactiveSince: ContinuousClock.Instant?
    private var previewAutoHideTask: Task<Void, Never>?
    private var panel: FloatingLyricsPanel?
    private var modifierTask: Task<Void, Never>?
    private var started = false
    private var queryActive = false
    private var pendingReason: String?
    private var polling: Task<Void, Never>?
    private var cacheTask: Task<Void, Never>?
    private var currentCatalogID: String?
    private var rememberedMatches: RememberedCatalogMatches
    private var generation = UUID()
    private var distributedObserver: (any NSObjectProtocol)?
    private var workspaceObservers: [any NSObjectProtocol] = []
    private var lastAppleEventError: Int?

    init(demo: Bool) {
        self.demo = demo
        self.player = demo ? DemoPlaybackProvider() : MusicPlaybackProvider()
        let defaults = UserDefaults.standard
        self.interfaceLanguage = defaults.string(forKey: PreferenceKey.interfaceLanguage)
            .flatMap(InterfaceLanguage.init(rawValue:)) ?? .system
        self.chineseLyricsStyle = defaults.string(forKey: PreferenceKey.chineseLyricsStyle)
            .flatMap(ChineseLyricsStyle.init(rawValue:)) ?? .simplified
        self.rememberedMatches = defaults.data(forKey: PreferenceKey.rememberedCatalogMatches).flatMap {
            try? JSONDecoder().decode(RememberedCatalogMatches.self, from: $0)
        } ?? RememberedCatalogMatches()
        self.allowCatalogLookup = defaults.bool(forKey: PreferenceKey.allowCatalogLookup)
        if let data = defaults.data(forKey: PreferenceKey.floatingLyricsStyle),
           let style = try? JSONDecoder().decode(FloatingLyricsStyle.self, from: data) {
            self.floatingStyle = style
        }
    }

    func start() {
        guard !started else { return }
        started = true
        running = musicIsRunning
        if !demo {
            distributedObserver = DistributedNotificationCenter.default().addObserver(
                forName: NSNotification.Name("com.apple.Music.playerInfo"), object: nil, queue: .main
            ) { [weak self] notification in
                let payload = Self.safePayload(notification.userInfo)
                Task { @MainActor [weak self] in self?.musicEvent(payload) }
            }
            let center = NSWorkspace.shared.notificationCenter
            for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
                workspaceObservers.append(center.addObserver(forName: name, object: nil, queue: .main) {
                    [weak self] notification in
                    let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                    guard app?.bundleIdentifier == "com.apple.Music" else { return }
                    Task { @MainActor [weak self] in self?.refreshRunningState() }
                })
            }
            workspaceObservers.append(center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) {
                [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.refreshRunningState()
                    self.requestPlayback("system wake")
                }
            })
        }
        log("probe", demo ? "Synthetic demo mode" : "Started · Music running: \(running)")
        beginConnection(reason: "automatic connect")
    }

    func connect() {
        beginConnection(reason: "manual reconnect")
    }

    private func beginConnection(reason: String) {
        permissionDenied = false
        connected = true
        lastAppleEventError = nil
        schedulePolling()
        if !demo { refreshRunningState() }
        requestPlayback(reason)
    }

    func refresh() {
        requestPlayback("manual refresh")
        fetchCurrent()
    }

    func inspectCache(songInput: String, panel: LyricsPanelState) {
        let text = songInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty {
            runCache(track: nil, apply: false, panel: panel)
        } else if let id = CatalogSongID.parse(text) {
            let target = TrackMetadata(catalogID: id, title: "", artist: "", album: nil, duration: 0)
            runCache(track: target, apply: false, panel: panel)
        } else {
            log("cache", "Enter a catalog song ID or an Apple Music song link")
        }
    }

    func useSongLinkForCurrentTrack(_ songInput: String, panel: LyricsPanelState) {
        guard let current = track, let id = CatalogSongID.parse(songInput) else {
            log("cache", "Start playback and paste the link for that song")
            return
        }
        currentCatalogID = id
        runCache(track: current.withCatalogID(id), apply: true, panel: panel)
    }

    func fetchCurrent() {
        guard let track else {
            log("cache", "No current track to fetch")
            return
        }
        if demo {
            loadDemo(track)
        } else if let currentCatalogID {
            runCache(track: track.withCatalogID(currentCatalogID), apply: true)
        } else {
            runCache(track: track, apply: true, rememberedID: rememberedMatches.catalogID(for: track))
        }
    }

    func setPreviewVisible(_ visible: Bool) {
        guard previewVisible != visible else { return }
        previewVisible = visible
        reschedulePreviewAutoHide()
    }

    func togglePreview() {
        setPreviewVisible(!previewVisible)
    }

    private var previewHideDeadline: ContinuousClock.Instant? {
        inactiveSince.flatMap { floatingStyle.hideDeadline(for: state, since: $0) }
    }

    private func reschedulePreviewAutoHide() {
        previewAutoHideTask?.cancel()
        previewAutoHideTask = nil
        synchronizePreviewWindows()
        guard panel?.isVisible == true, let deadline = previewHideDeadline else { return }
        previewAutoHideTask = Task { [weak self] in
            do {
                try await ContinuousClock().sleep(until: deadline, tolerance: nil)
            } catch {
                return
            }
            guard !Task.isCancelled, let self else { return }
            self.previewAutoHideTask = nil
            self.synchronizePreviewWindows()
        }
    }

    private func synchronizePreviewWindows() {
        let hasLyrics = state == .stopped ? stoppedPreview != nil : document != nil
        guard previewVisible, state != .unavailable, hasLyrics, previewHideDeadline.map({ $0 > .now }) ?? true else {
            panel?.orderOut(nil)
            synchronizePreviewInput()
            return
        }

        if panel == nil {
            let window = FloatingLyricsPanel(contentRect: NSRect(x: 0, y: 0, width: 620,
                                                                  height: floatingStyle.panelHeight),
                                             styleMask: [.borderless, .nonactivatingPanel, .resizable],
                                             backing: .buffered, defer: false)
            window.title = interfaceLanguage.text("Desktop Lyrics")
            window.level = .floating
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            window.hidesOnDeactivate = false
            window.becomesKeyOnlyIfNeeded = true
            window.isReleasedWhenClosed = false
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = false
            window.isMovableByWindowBackground = false
            window.animationBehavior = .none
            window.contentView = NSHostingView(rootView: LivePreview(model: self))
            window.updateMouseHandling(clickThrough: floatingStyle.clickThrough)
            window.center()
            panel = window
        }

        if let panel, !panel.isVisible { panel.orderFrontRegardless() }
        synchronizePreviewInput()
    }

    private func resizePreview() {
        guard let panel else { return }
        var frame = panel.frame
        frame.origin.y -= (floatingStyle.panelHeight - frame.height) / 2
        frame.size.height = floatingStyle.panelHeight
        panel.setFrame(frame, display: panel.isVisible)
        panel.updateMouseHandling(clickThrough: floatingStyle.clickThrough)
    }

    private func synchronizePreviewInput() {
        panel?.updateMouseHandling(clickThrough: floatingStyle.clickThrough)
        guard floatingStyle.clickThrough, panel?.isVisible == true else {
            modifierTask?.cancel()
            modifierTask = nil
            return
        }
        guard modifierTask == nil else { return }
        modifierTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(20))
                guard !Task.isCancelled, let self else { break }
                panel?.updateMouseHandling(clickThrough: floatingStyle.clickThrough)
            }
        }
    }

    func copyDiagnostics() {
        let report = Diagnostics(demo: demo, connected: connected, running: running, playbackState: state,
                                 calibrationMode: calibrationMode.rawValue, track: track, position: actual,
                                 estimatedPosition: clock.anchor?.estimated(at: .now),
                                 drift: drift, querySeconds: latency, calibrationMetrics: calibrationMetrics,
                                 calibrationAt: lastCalibration,
                                 cacheStatus: inspection?.status, schema: inspection?.schema ?? [],
                                 indexedCount: inspection?.indexedCount, cacheIndexCounts: inspection?.indexCounts,
                                 cacheExaminedBodies: inspection?.examinedBodies,
                                 cacheDecodedResponses: inspection?.decodedResponses,
                                 cacheCandidates: inspection?.candidates ?? [],
                                 cacheLookupStatus: inspection?.lookupStatus,
                                 searchLimited: inspection?.searchLimited,
                                 cacheFileReads: inspection?.scannedFiles, match: inspection?.matchReason,
                                 matchedTrack: inspection?.matchedTrack, cacheSeconds: inspection?.elapsed,
                                 cacheAttempts: inspection?.attemptCount,
                                 parseSeconds: inspection?.parseElapsed, parseStatus: inspection?.parseStatus,
                                 lyricsLocale: inspection?.lyricsLocale, chineseLyricsStyle: chineseLyricsStyle.rawValue,
                                 timing: document?.parsed.timingPrecision.rawValue,
                                 lyricLineCount: document?.parsed.lines.count, segmentCount: segmentCount,
                                 parserWarnings: document?.parsed.warnings ?? [], entries: logs)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var value = encoder.singleValueContainer()
            try value.encode(date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
        }
        guard let data = try? encoder.encode(report), let text = String(data: data, encoding: .utf8) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        log("probe", "Diagnostics copied")
    }

    var segmentCount: Int? {
        document?.parsed.lines.reduce(0) { $0 + $1.segments.count }
    }

    private var musicIsRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music").isEmpty
    }

    private func refreshRunningState() {
        let isRunning = musicIsRunning
        guard running != isRunning else { return }
        running = isRunning
        log("playback", "Music running: \(isRunning)")
        schedulePolling()
        if isRunning {
            requestPlayback("Music launch")
        } else {
            apply(PlayerReading(running: false, state: .unavailable), capturedAt: .now, reason: "Music exit")
        }
    }

    private func schedulePolling() {
        polling?.cancel()
        polling = nil
        guard connected, demo || running else { return }
        let interval = calibrationMode.interval
        polling = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: interval)
                guard !Task.isCancelled, let self else { break }
                if !demo { refreshRunningState() }
                requestPlayback("polling")
            }
        }
    }

    private func requestPlayback(_ reason: String) {
        guard connected, !permissionDenied, demo || running else { return }
        if queryActive {
            if reason != "polling" { pendingReason = reason }
            return
        }
        queryActive = true
        let mode = calibrationMode
        Task {
            let before = ContinuousClock.now
            defer {
                queryActive = false
                if let pending = pendingReason {
                    pendingReason = nil
                    requestPlayback(pending)
                }
            }
            do {
                let sample = try await player.read()
                let after = ContinuousClock.now
                let elapsed = before.duration(to: after)
                latency = elapsed.secondsDouble
                if !demo, !musicIsRunning || !sample.running {
                    refreshRunningState()
                    return
                }
                if sample.appleEventError != lastAppleEventError {
                    lastAppleEventError = sample.appleEventError
                    if let error = sample.appleEventError { log("playback", "Apple Event error \(error)") }
                }
                if sample.appleEventError == -1743 || sample.appleEventError == -1744 {
                    permissionDenied = true
                    connected = false
                    schedulePolling()
                    log("permissions", "Automation unavailable · use Reconnect after checking System Settings")
                }
                apply(sample, capturedAt: before.advanced(by: elapsed / 2), reason: reason)
                if mode == calibrationMode, sample.position != nil {
                    calibrationMetrics.record(latency: elapsed.secondsDouble, drift: drift)
                }
            } catch {
                connected = false
                schedulePolling()
                apply(PlayerReading(running: running, state: .unavailable), capturedAt: .now, reason: reason)
                log("playback", "Playback helper failed · Connect to retry")
            }
        }
    }

    private func apply(_ sample: PlayerReading, capturedAt: ContinuousClock.Instant, reason: String) {
        let changedTrack = track != sample.track
        let changedState = state != sample.state
        if changedState {
            inactiveSince = sample.state == .paused || sample.state == .stopped ? capturedAt : nil
            stoppedPreview = nil
            if sample.state == .stopped {
                let position = sample.position ?? clock.anchor?.estimated(at: capturedAt) ?? actual ?? 0
                if let frame = timeline?.previewWhenStopped(at: position) {
                    stoppedPreview = StoppedLyricsPreview(frame: frame, position: position, trackDuration: track?.duration)
                }
            }
        }
        running = sample.running
        state = sample.state
        actual = sample.position
        lastCalibration = Date()
        if let position = sample.position {
            let value = PlaybackSample(track: sample.track, position: position, state: sample.state,
                                       capturedAt: capturedAt)
            drift = clock.accept(value, threshold: 0.12, force: reason != "polling")
            if let drift, abs(drift) >= 0.12 {
                log("sync", String(format: "Anchor corrected · drift %+.3f s · query %.3f s", drift, latency ?? 0))
            }
        } else {
            clock = PlaybackClock()
            drift = nil
        }
        if changedState || changedTrack {
            let detail = sample.track.map { "\($0.title) — \($0.artist)" } ?? "no current track"
            let query = latency.map { String(format: " · query %.3f s", $0) } ?? ""
            log("playback", "\(sample.state.rawValue) · \(detail) · \(reason)\(query)")
        }
        if changedTrack {
            track = sample.track
            currentCatalogID = nil
            cacheTask?.cancel()
            generation = UUID()
            cacheWorking = false
            catalogResolvedWithoutLyrics = false
            inspection = nil
            updateLyrics(nil, raw: nil)
            if track != nil { fetchCurrent() }
        } else if changedState {
            reschedulePreviewAutoHide()
        }
    }

    private func runCache(track: TrackMetadata?, apply: Bool, panel: LyricsPanelState? = nil,
                          rememberedID: String? = nil) {
        cacheTask?.cancel()
        let request = UUID()
        generation = request
        cacheWorking = true
        let provider = cache
        let allowCatalogLookup = self.allowCatalogLookup
        cacheTask = Task {
            do {
                var result: CacheResult
                var resolvedID: String?
                var usedRememberedMatch = false
                if apply, let track {
                    let target = rememberedID.map { track.withCatalogID($0) } ?? track
                    let preferred = try await provider.inspectWaitingForLyrics(for: target)
                    if rememberedID != nil, preferred.document == nil {
                        try Task.checkCancellation()
                        result = try await provider.inspect(track: track)
                    } else {
                        result = preferred
                        usedRememberedMatch = rememberedID != nil
                    }
                } else {
                    result = try await provider.inspect(track: track)
                }
                if allowCatalogLookup, apply, let track, track.catalogID == nil, result.document == nil,
                   let id = try? await catalogResolver.resolveID(for: track) {
                    try Task.checkCancellation()
                    resolvedID = id
                    result = try await provider.inspect(track: track.withCatalogID(id))
                }
                guard generation == request, !Task.isCancelled else { return }
                cacheWorking = false
                if apply { catalogResolvedWithoutLyrics = resolvedID != nil && result.document == nil }
                inspection = result.inspection
                let report = result.inspection
                if apply {
                    if result.document != nil || document == nil {
                        updateLyrics(result.document, raw: result.rawTTML)
                    }
                    if result.document != nil, let playback = self.track, let matched = report.matchedTrack,
                       rememberedMatches.record(playbackTrack: playback, matchedTrack: matched),
                       let data = try? JSONEncoder().encode(rememberedMatches) {
                        UserDefaults.standard.set(data, forKey: PreferenceKey.rememberedCatalogMatches)
                    }
                }
                let count = report.indexedCount.map(String.init) ?? "unknown"
                let identity = (track?.catalogID ?? report.matchedTrack?.catalogID ?? resolvedID).map { "catalog \($0) · " } ?? ""
                let panelLabel = panel.map { "panel \($0.rawValue.lowercased()) · " } ?? ""
                let keys = report.indexCounts.map { " · lyrics keys \($0.lyricsKeys)/\($0.responses), syllable keys \($0.syllableLyricsKeys)" } ?? ""
                var details = [
                    "\(identity)\(panelLabel)\(report.status) · indexed \(count)" + keys,
                    "bodies \(report.examinedBodies), decoded \(report.decodedResponses)",
                    report.lookupStatus, report.matchReason, report.parseStatus,
                ]
                if let parsed = result.document?.parsed {
                    let segments = parsed.lines.reduce(0) { $0 + $1.segments.count }
                    details.append("\(parsed.timingPrecision.rawValue) · \(parsed.lines.count) lines · \(segments) timed segments")
                }
                if usedRememberedMatch { details.append("remembered catalog ID") }
                if resolvedID != nil { details.append("resolved Apple catalog ID") }
                if let locale = report.lyricsLocale { details.append("cached locale \(locale)") }
                if report.attemptCount > 1 { details.append("\(report.attemptCount) attempts") }
                if report.searchLimited { details.append("bounded search") }
                details.append(String(format: "%.3f s", report.elapsed))
                log("cache", details.joined(separator: " · "))
            } catch is CancellationError {
                if generation == request { cacheWorking = false }
            } catch {
                if generation == request {
                    cacheWorking = false
                    log("cache", "Inspection failed")
                }
            }
        }
    }

    private func updateLyrics(_ value: LyricsDocument?, raw: String?) {
        timeline = value.map { LyricsTimeline(lines: $0.parsed.lines, trackDuration: $0.track.duration) }
        document = value
        rawTTML = raw
        reschedulePreviewAutoHide()
    }

    private func loadDemo(_ track: TrackMetadata) {
        let ttml = """
        <tt xmlns="http://www.w3.org/ns/ttml" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" itunes:timing="Word">
          <body><div>
            <p begin="6" end="9.6"><span begin="6" end="9.6">Light on the landing</span></p>
            <p begin="17" end="21"><span begin="17" end="18.3">星の</span><span begin="18.3" end="20">道</span></p>
            <p begin="21" end="24">The quiet room</p>
          </div></body>
        </tt>
        """
        if let parsed = try? TTMLParser.parse(ttml) {
            updateLyrics(LyricsDocument(track: track, source: .syntheticFixture, parsed: parsed), raw: ttml)
        }
    }

    private func musicEvent(_ payload: String) {
        log("notification", payload.isEmpty ? "playerInfo received" : "playerInfo · " + payload)
        refreshRunningState()
        if calibrationMode != .polling { requestPlayback("playerInfo") }
    }

    nonisolated private static func safePayload(_ userInfo: [AnyHashable: Any]?) -> String {
        ["Player State", "Name", "Artist", "Album", "Total Time", "Position"].compactMap { key in
            guard let value = userInfo?[key] else { return nil }
            if let text = value as? String { return "\(key)=\(text.prefix(180))" }
            if let number = value as? NSNumber { return "\(key)=\(number)" }
            return nil
        }.joined(separator: " · ")
    }

    private func log(_ category: String, _ message: String) {
        if logs.count >= 160 { logs.removeFirst() }
        logs.append(LogEntry(category: category, message: message))
        logger.debug("\(category, privacy: .public) \(message, privacy: .private)")
    }
}


private extension TrackMetadata {
    func withCatalogID(_ catalogID: String) -> TrackMetadata {
        TrackMetadata(id: id, catalogID: catalogID, title: title, artist: artist, album: album, duration: duration)
    }
}
