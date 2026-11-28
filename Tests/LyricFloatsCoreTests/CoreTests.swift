import CSQLite
import Foundation
@testable import LyricFloatsCore
import Testing

@Test func appleMediaTimelineAndUnicode() throws {
    let value = try TTMLParser.parse("""
    <tt xmlns="http://www.w3.org/ns/ttml" xmlns:a="http://music.apple.com/lyric-ttml-internal"
        xmlns:ttm="http://www.w3.org/ns/ttml#metadata" a:timing="Syllable">
      <head><metadata><p begin="1">Excluded metadata</p></metadata></head>
      <body><div><p begin="00:00:10.000" end="00:13.000" ttm:agent="v1">「<span begin="10.2" end="11.2">今<span>日</span></span> <span begin="11.2" end="12.0">e&#x301;👩‍🚀</span>」<span ttm:role="x-bg" begin="12" end="13"><span begin="12.1" end="12.9">唱</span></span><span ttm:role="x-translation">Today</span><span ttm:role="x-romanization">kyō</span></p></div></body>
    </tt>
    """)
    #expect(value.timingPrecision == .syllable)
    #expect(value.lines.map(\.role) == [.primary, .background, .translation, .romanization])
    let line = try #require(value.lines.first)
    #expect(line.agent == "v1")
    #expect(line.text == "「今日 e\u{301}👩‍🚀」")
    #expect(line.segments.map(\.startTime) == [10.2, 11.2])
    #expect(line.segments.map(\.utf16Range) == [1..<3, 4..<11])
    #expect(value.lines.first { $0.role == .background }?.segments.first?.endTime == 12.9)
    #expect(value.warnings.isEmpty)
}

@Test func relativeTimeAndLineTiming() throws {
    let value = try TTMLParser.parse("""
    <tt xmlns:ttp="http://www.w3.org/ns/ttml#parameter" ttp:frameRate="25" ttp:tickRate="100">
      <body begin="1s"><div begin="500ms"><p begin="2s" dur="2s"><span begin="25f" dur="25t">조용</span><br/>밤</p>
      <p begin="00:00:05:10">A line</p></div></body>
    </tt>
    """, timing: .parentRelative)
    #expect(value.timingPrecision == .segment)
    let first = try #require(value.lines.first)
    #expect(first.startTime == 3.5)
    #expect(first.segments.first?.startTime == 4.5)
    #expect(first.segments.first?.endTime == 4.75)
    #expect(first.text == "조용\n밤")
    #expect(value.lines.dropFirst().first?.startTime == 6.9)
    let incomplete = try TTMLParser.parse("""
    <tt><body><p begin="1" end="5"><span begin="2">Only a line</span><span begin="4" end="3">!</span></p></body></tt>
    """)
    #expect(incomplete.timingPrecision == .line)
    #expect(incomplete.lines.first?.text == "Only a line!")
    #expect(!incomplete.warnings.isEmpty)
}

@Test func rejectsInvalidOrUnsafeXML() {
    for xml in ["<tt><body>", "<html/>", "<!DOCTYPE tt [<!ENTITY leak SYSTEM 'file:///tmp/example'>]><tt/>"] {
        #expect(throws: TTMLFailure.self) { try TTMLParser.parse(xml) }
    }
}

@Test func timelineSupportsOverlapGapsAndReverseSeek() throws {
    let parsed = try TTMLParser.parse("""
    <tt><body><div><p begin="2" end="9">第一行</p><p begin="3" end="5"><span begin="3" end="5">두 번째</span></p><p begin="11">after a gap</p><p begin="13">last</p></div></body></tt>
    """)
    let timeline = LyricsTimeline(lines: parsed.lines, trackDuration: 15)
    #expect(timeline.frame(at: 1).current == nil)
    #expect(timeline.frame(at: 4).active.map(\.text) == ["第一行", "두 번째"])
    #expect(timeline.frame(at: 4).segment(at: 4)?.progress(at: 4) == 0.5)
    #expect(timeline.frame(at: 5).current?.text == "第一行")
    #expect(timeline.frame(at: 9).current == nil)
    #expect(timeline.frame(at: 10, offset: 1).current?.text == "after a gap")
    #expect(timeline.frame(at: 13).current?.text == "last")
    #expect(timeline.frame(at: 15).current == nil)
    #expect(timeline.frame(at: 0).next?.text == "第一行")
}

@Test func playbackClockHandlesJitterPauseRateSeekAndTrackChanges() {
    let now = ContinuousClock.now
    let a = TrackMetadata(id: "a", title: "Alpha", artist: "Artist", album: "Album", duration: 30)
    let b = TrackMetadata(id: "b", title: "Beta", artist: "Artist", album: "Album", duration: 10)
    var clock = PlaybackClock()
    func sample(_ position: Double, _ time: Duration, track: TrackMetadata = a,
                state: PlaybackState = .playing, rate: Double = 1) -> PlaybackSample {
        PlaybackSample(track: track, position: position, state: state, rate: rate, capturedAt: now.advanced(by: time))
    }
    #expect(clock.accept(sample(2, .zero), threshold: 0.12) == nil)
    #expect(clock.anchor?.estimated(at: now.advanced(by: .seconds(1))) == 3)
    let jitter = clock.accept(sample(3.05, .seconds(1)), threshold: 0.12)
    #expect(abs((jitter ?? 0) - 0.05) < 0.000_001)
    #expect(clock.anchor?.position == 2)
    #expect(clock.accept(sample(10, .seconds(2)), threshold: 0.12) == 6)
    #expect(clock.accept(sample(11, .seconds(3), state: .paused), threshold: 0.12) == nil)
    #expect(clock.anchor?.estimated(at: now.advanced(by: .seconds(20))) == 11)
    #expect(clock.accept(sample(11, .seconds(20), rate: 0.5), threshold: 0.12) == nil)
    #expect(clock.anchor?.estimated(at: now.advanced(by: .seconds(22))) == 12)
    #expect(clock.accept(sample(1, .seconds(22)), threshold: 0.12) == -11)
    #expect(clock.accept(sample(0, .seconds(23), track: b), threshold: 0.12) == nil)
    #expect(clock.anchor?.estimated(at: now.advanced(by: .seconds(40))) == 10)
}

@Test func cacheInspectAndFindIndexedInlineAndExternalLyrics() async throws {
    let fixture = try CacheFixture()
    defer { fixture.cleanup() }
    try fixture.insert(id: 1, body: response(catalogID: "321", artist: "Example", localization: .dictionary))
    try fixture.insert(id: 2, body: response(catalogID: "322", artist: "Other artist", localization: .jsonString), external: true)
    let before = try Data(contentsOf: fixture.root.appendingPathComponent("Cache.db"))
    let provider = AppleMusicCacheProvider(root: fixture.root)
    let report = try await provider.inspect()
    #expect(report.inspection.indexedCount == 2)
    #expect(report.inspection.databaseReadable)
    #expect(report.rawTTML == nil)
    let metadata = TrackMetadata(title: "A song", artist: "EXAMPLE", album: "An album", duration: 123)
    let hit = try await provider.inspect(track: metadata)
    #expect(hit.document?.parsed.lines.first?.text == "Echo")
    #expect(hit.inspection.matchedTrack?.catalogID == "321")
    let direct = TrackMetadata(catalogID: "322", title: "", artist: "", album: nil, duration: 0)
    let second = try await provider.inspect(track: direct)
    #expect(second.document?.parsed.timingPrecision == .segment)
    #expect(second.inspection.matchReason == "Exact catalog ID")
    #expect(try Data(contentsOf: fixture.root.appendingPathComponent("Cache.db")) == before)
}

@Test func cacheRejectsAmbiguityAndWrongVersions() async throws {
    let fixture = try CacheFixture()
    defer { fixture.cleanup() }
    try fixture.insert(id: 1, body: response(catalogID: "123", artist: "Singer"))
    try fixture.insert(id: 2, body: response(catalogID: "456", artist: "Singer"))
    let provider = AppleMusicCacheProvider(root: fixture.root)
    let same = TrackMetadata(title: "A song", artist: "Singer", album: "An album", duration: 123)
    let verdict = try await provider.inspect(track: same)
    #expect(verdict.document == nil)
    #expect(verdict.inspection.lookupStatus == "Ambiguous")
    for mismatch in [
        TrackMetadata(title: "A song (Live)", artist: "Singer", album: "An album", duration: 123),
        TrackMetadata(title: "A song", artist: "Singer", album: "Another edition", duration: 123),
        TrackMetadata(title: "A song", artist: "Singer", album: "An album", duration: 130),
        TrackMetadata(catalogID: "789", title: "A song", artist: "Singer", album: "An album", duration: 123),
    ] {
        #expect(try await provider.fetchLyrics(for: mismatch) == nil)
    }
}

@Test func cacheFallsBackWhenSchemaIsUnexpectedAndHandlesMissingDatabase() async throws {
    let fixture = try CacheFixture()
    defer { fixture.cleanup() }
    try fixture.exec("DROP TABLE cfurl_cache_receiver_data")
    let data = try response(catalogID: "123", artist: "Singer")
    try data.write(to: fixture.root.appendingPathComponent("fsCachedData").appendingPathComponent(UUID().uuidString))
    let track = TrackMetadata(catalogID: "123", title: "", artist: "", album: nil, duration: 0)
    let result = try await AppleMusicCacheProvider(root: fixture.root).inspect(track: track)
    #expect(result.inspection.status.contains("unsupported"))
    #expect(result.rawTTML != nil)
    let missing = fixture.root.appendingPathComponent("absent")
    let missingResult = try await AppleMusicCacheProvider(root: missing).inspect(track: track)
    #expect(missingResult.document == nil)
    #expect(!missingResult.inspection.databaseReadable)
    #expect(!FileManager.default.fileExists(atPath: missing.path))
}

private final class CacheFixture {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private var db: OpaquePointer?

    init() throws {
        try FileManager.default.createDirectory(at: root.appendingPathComponent("fsCachedData"),
                                                withIntermediateDirectories: true)
        guard sqlite3_open(root.appendingPathComponent("Cache.db").path, &db) == SQLITE_OK else {
            cleanup()
            throw FixtureError.sql
        }
        try exec("""
            CREATE TABLE cfurl_cache_response (entry_ID INTEGER, request_key TEXT, time_stamp REAL);
            CREATE TABLE cfurl_cache_receiver_data (entry_ID INTEGER, isDataOnFS INTEGER, receiver_data BLOB);
            """)
    }

    func exec(_ sql: String) throws {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw FixtureError.sql }
    }

    func insert(id: Int, body: Data, external: Bool = false) throws {
        var payload = body
        if external {
            let file = UUID().uuidString
            try body.write(to: root.appendingPathComponent("fsCachedData").appendingPathComponent(file))
            payload = Data(file.utf8)
        }
        let hex = payload.map { String(format: "%02x", $0) }.joined()
        try exec("""
            INSERT INTO cfurl_cache_response VALUES (\(id), 'https://invalid.example/song?include=syllable-lyrics', \(id));
            INSERT INTO cfurl_cache_receiver_data VALUES (\(id), \(external ? 1 : 0), X'\(hex)');
            """)
    }

    func cleanup() {
        if let db { sqlite3_close(db) }
        db = nil
        try? FileManager.default.removeItem(at: root)
    }
}

private enum FixtureError: Error { case sql }
private enum SampleLocalization { case plain, dictionary, jsonString }

private func response(catalogID: String, artist: String, localization: SampleLocalization = .plain,
                      title: String = "A song", album: String = "An album",
                      durationMillis: Int = 123_100) throws -> Data {
    let xml = """
    <tt><body><div><p begin="1" end="3"><span begin="1" end="3">Echo</span></p></div></body></tt>
    """
    let localized: Any
    switch localization {
    case .plain: localized = xml
    case .dictionary: localized = ["en-US": xml]
    case .jsonString:
        localized = String(decoding: try JSONSerialization.data(withJSONObject: ["en-US": xml]), as: UTF8.self)
    }
    return try JSONSerialization.data(withJSONObject: [
        "data": [[
            "id": catalogID,
            "attributes": ["name": title, "artistName": artist, "albumName": album, "durationInMillis": durationMillis],
            "relationships": ["syllable-lyrics": ["data": [["attributes": ["ttmlLocalizations": localized]]]]],
        ]],
    ])
}

@Test func cacheReadsCommittedWALWithoutChangingCacheFiles() async throws {
    let fixture = try CacheFixture()
    defer { fixture.cleanup() }
    try fixture.exec("PRAGMA journal_mode=WAL; PRAGMA wal_autocheckpoint=0;")
    try fixture.insert(id: 1, body: response(catalogID: "800", artist: "Example"))
    let names = ["Cache.db", "Cache.db-wal", "Cache.db-shm"]
    let paths = names.map { fixture.root.appendingPathComponent($0) }
    let before = try paths.map { try Data(contentsOf: $0) }
    let provider = AppleMusicCacheProvider(root: fixture.root)
    let requested = TrackMetadata(catalogID: "800", title: "", artist: "", album: nil, duration: 0)
    let result = try await provider.inspect(track: requested)
    #expect(result.document?.parsed.lines.first?.text == "Echo")
    #expect(try paths.map { try Data(contentsOf: $0) } == before)
}

@Test func retainsHeadTranslationsAndRomanizationByLineKey() throws {
    let parsed = try TTMLParser.parse("""
    <tt xmlns:a="http://music.apple.com/lyric-ttml-internal">
      <head><metadata><a:iTunesMetadata>
        <a:translations><a:translation xml:lang="en"><a:text for="L1">Snow</a:text></a:translation>
        <a:translation type="replacement"><a:text for="L1">Replacement</a:text></a:translation></a:translations>
        <a:transliterations><a:transliteration xml:lang="ja-Latn"><a:text for="L1">yuki</a:text></a:transliteration></a:transliterations>
      </a:iTunesMetadata></metadata></head>
      <body><div><p a:key="L1" begin="2" end="4">雪</p></div></body>
    </tt>
    """)
    let translation = try #require(parsed.lines.first { $0.role == .translation })
    #expect(translation.text == "Snow")
    #expect(translation.startTime == 2)
    #expect(translation.key == "L1")
    #expect(translation.language == "en")
    #expect(parsed.lines.first { $0.role == .romanization }?.text == "yuki")
    #expect(parsed.lines.count == 3)
    #expect(parsed.timingPrecision == .line)
}

@Test func cacheDoesNotOpenAnActiveRollbackJournal() async throws {
    let fixture = try CacheFixture()
    defer { fixture.cleanup() }
    try fixture.exec("BEGIN IMMEDIATE")
    try fixture.insert(id: 1, body: response(catalogID: "801", artist: "Example"))
    let journal = fixture.root.appendingPathComponent("Cache.db-journal")
    let before = try Data(contentsOf: journal)
    let track = TrackMetadata(catalogID: "801", title: "", artist: "", album: nil, duration: 0)
    let result = try await AppleMusicCacheProvider(root: fixture.root).inspect(track: track)
    #expect(result.document == nil)
    #expect(result.inspection.status.contains("rollback journal"))
    #expect(result.inspection.lookupStatus.contains("Inconclusive"))
    #expect(try Data(contentsOf: journal) == before)
    try fixture.exec("ROLLBACK")
}

@Test func catalogSongIDAcceptsOnlySongIDsAndSongLinks() {
    #expect(CatalogSongID.parse("  12345\n") == "12345")
    #expect(CatalogSongID.parse("https://music.apple.com/us/album/example/100?i=200") == "200")
    #expect(CatalogSongID.parse("https://music.apple.com/us/song/example/200") == "200")
    #expect(CatalogSongID.parse("https://music.apple.com/us/album/example/100") == nil)
    #expect(CatalogSongID.parse("https://music.apple.com/us/album/example/100?i=200&i=201") == nil)
    #expect(CatalogSongID.parse("https://music.apple.com.example/us/song/example/200") == nil)
    #expect(CatalogSongID.parse("ABCDEF0123456789") == nil)
}

@Test func cacheCountsRequestKeysThatDoNotJoinAndTracksDecodeFailures() async throws {
    let fixture = try CacheFixture()
    defer { fixture.cleanup() }
    try fixture.insert(id: 1, body: Data("non-JSON response".utf8))
    try fixture.exec("""
    INSERT INTO cfurl_cache_response VALUES
    (2, 'https://invalid.example/syllable-lyrics', 2),
    (3, 'https://invalid.example/lyrics', 3),
    (4, 'https://invalid.example/other', 4);
    """)
    let track = TrackMetadata(catalogID: "200", title: "", artist: "", album: nil, duration: 0)
    let report = try await AppleMusicCacheProvider(root: fixture.root).inspect(track: track).inspection
    #expect(report.indexCounts?.responses == 4)
    #expect(report.indexCounts?.lyricsKeys == 3)
    #expect(report.indexCounts?.syllableLyricsKeys == 2)
    #expect(report.indexedCount == 1)
    #expect(report.examinedBodies == 1)
    #expect(report.decodedResponses == 0)
}

@Test func cacheReportsMetadataMismatchAndLetsExplicitCatalogIDResolveIt() async throws {
    let fixture = try CacheFixture()
    defer { fixture.cleanup() }
    try fixture.insert(id: 1, body: response(catalogID: "200", artist: "Catalog Name"))
    let provider = AppleMusicCacheProvider(root: fixture.root)
    let playing = TrackMetadata(id: "local", title: "A song", artist: "Local Name", album: "An album", duration: 123)
    let automatic = try await provider.inspect(track: playing)
    #expect(automatic.document == nil)
    let candidate = try #require(automatic.inspection.candidates.first)
    #expect(candidate.track.catalogID == "200")
    #expect(candidate.differingFields == ["artist"])
    #expect(candidate.hasTTML)

    let explicit = TrackMetadata(id: playing.id, catalogID: "200", title: playing.title,
                                 artist: playing.artist, album: playing.album, duration: playing.duration)
    let lookup = try await provider.inspect(track: explicit)
    #expect(lookup.inspection.matchReason == "Exact catalog ID")
    #expect(lookup.document?.track.id == playing.id)
    #expect(lookup.document?.parsed.lines.first?.text == "Echo")
    #expect(lookup.inspection.candidates.first?.differingFields == [])

    let missing = TrackMetadata(catalogID: "201", title: "A song", artist: "Catalog Name",
                                album: "An album", duration: 123)
    let unmatched = try await provider.inspect(track: missing)
    #expect(unmatched.document == nil)
    #expect(unmatched.inspection.candidates.first?.differingFields == ["catalog ID"])
}

@Test func cacheMatchesSimplifiedAndTraditionalWithoutAllowingDifferentVersions() async throws {
    let fixture = try CacheFixture()
    defer { fixture.cleanup() }
    try fixture.insert(id: 1, body: response(catalogID: "301", artist: "張樂",
                                            title: "雲與風", album: "飛行記錄"))
    let track = TrackMetadata(title: "云与风", artist: "张乐", album: "飞行记录", duration: 123)
    let provider = AppleMusicCacheProvider(root: fixture.root)
    let result = try await provider.inspect(track: track)
    #expect(result.document != nil)
    #expect(result.inspection.matchReason.contains("simplified/traditional normalization"))

    let live = TrackMetadata(title: "云与风", artist: "张乐", album: "现场记录", duration: 123)
    let mismatch = try await provider.inspect(track: live)
    #expect(mismatch.document == nil)
    #expect(mismatch.inspection.candidates.first?.differingFields == ["album"])

    try fixture.insert(id: 2, body: response(catalogID: "302", artist: "张乐",
                                            title: "云与风", album: "飞行记录"))
    let ambiguous = try await provider.inspectWaitingForLyrics(for: track, delays: [.zero, .zero])
    #expect(ambiguous.document == nil)
    #expect(ambiguous.inspection.lookupStatus == "Ambiguous")
    #expect(ambiguous.inspection.attemptCount == 1)
}

@Test func playbackCacheRetryIsBoundedAndStopsOnHit() async throws {
    let fixture = try CacheFixture()
    defer { fixture.cleanup() }
    let provider = AppleMusicCacheProvider(root: fixture.root)
    let track = TrackMetadata(catalogID: "200", title: "", artist: "", album: nil, duration: 0)
    let miss = try await provider.inspectWaitingForLyrics(for: track, delays: [.zero, .zero])
    #expect(miss.document == nil)
    #expect(miss.inspection.attemptCount == 3)
    #expect(try await provider.inspect(track: track).inspection.attemptCount == 1)

    try fixture.insert(id: 1, body: response(catalogID: "200", artist: "Artist"))
    let hit = try await provider.inspectWaitingForLyrics(for: track, delays: [.zero, .zero])
    #expect(hit.document != nil)
    #expect(hit.inspection.attemptCount == 1)
}

@Test func simplifiedLyricsPreserveTimedSegmentsAndOriginalTTML() async throws {
    let fixture = try CacheFixture()
    defer { fixture.cleanup() }
    let xml = """
    <tt xml:lang="zh-Hant"><body><p begin="1" end="3"><span begin="1" end="2">風裡</span> 👩‍🚀 <span begin="2" end="3">飛</span></p></body></tt>
    """
    let body = try JSONSerialization.data(withJSONObject: [
        "data": [[
            "id": "501",
            "attributes": ["name": "雲與風", "artistName": "張樂", "albumName": "飛行記錄", "durationInMillis": 123_100],
            "relationships": ["syllable-lyrics": ["data": [["attributes": ["ttmlLocalizations": xml]]]]],
        ]],
    ])
    try fixture.insert(id: 1, body: body)
    let provider = AppleMusicCacheProvider(root: fixture.root, chineseStyle: .simplified)
    let result = try await provider.inspect(track: TrackMetadata(catalogID: "501", title: "", artist: "", album: nil, duration: 0))
    let line = try #require(result.document?.parsed.lines.first)
    #expect(line.text == "风里 👩‍🚀 飞")
    #expect(line.segments.map(\.text) == ["风里", "飞"])
    #expect(line.segments.map(\.utf16Range) == [0..<2, 9..<10])
    #expect(line.segments.map(\.startTime) == [1, 2])
    #expect(line.segments.map(\.endTime) == [2, 3])
    #expect(result.rawTTML == xml)
}

@Test func prefersRequestedChineseScriptAndPreservesJapaneseLyrics() throws {
    let locales = ["zh-Hant-TW", "zh-Hans-CN", "ja-JP"]
    #expect(ChineseLyricsStyle.simplified.preferredVariant(for: "zh-Hant-TW", among: locales) == "zh-Hans-CN")
    #expect(ChineseLyricsStyle.traditional.preferredVariant(for: "zh-TW", among: locales) == "zh-Hant-TW")
    #expect(ChineseLyricsStyle.simplified.preferredVariant(for: "ja-JP", among: locales) == nil)
    #expect(ChineseLyricsStyle.simplified.preferredVariant(for: "zh-Hant-CN", among: ["zh-Hant-CN", "zh-Hans-TW"]) == "zh-Hans-TW")
    let xml = """
    <tt xml:lang="ja"><body><p begin="1">風</p></body></tt>
    """
    let parsed = try TTMLParser.parse(xml)
    let track = TrackMetadata(title: "風", artist: "", album: nil, duration: 10)
    let display = ChineseLyricsStyle.simplified.display(parsed, locale: nil, track: track)
    #expect(display.lines.first?.text == "風")
}

@Test func rememberedCatalogMatchSurvivesRelaunchAndRejectsDifferentVersions() throws {
    let playing = TrackMetadata(id: "local", title: "云与风", artist: "张乐", album: "专辑", duration: 123)
    let matched = TrackMetadata(catalogID: "501", title: "Clouds and Wind", artist: "Zhang Le", album: "Album", duration: 124)
    var store = RememberedCatalogMatches()
    let recorded = store.record(playbackTrack: playing, matchedTrack: matched)
    let duplicate = store.record(playbackTrack: playing, matchedTrack: matched)
    #expect(recorded)
    #expect(!duplicate)
    let restored = try JSONDecoder().decode(RememberedCatalogMatches.self, from: JSONEncoder().encode(store))
    #expect(restored.catalogID(for: playing) == "501")

    let live = TrackMetadata(id: "local", title: "云与风", artist: "张乐", album: "现场", duration: 140)
    #expect(restored.catalogID(for: live) == nil)
    let wrongVersion = store.record(playbackTrack: live, matchedTrack: matched)
    #expect(!wrongVersion)
    #expect(store.catalogID(for: playing) == "501")
}

@Test func karaokeSweepSpendsProgressOnMeasuredWidthInVisualOrder() {
    let fragments: [CGFloat] = [20, 60, 40]
    #expect(KaraokeSweep.revealedWidths(fragments, progress: 0) == [0, 0, 0])
    #expect(KaraokeSweep.revealedWidths(fragments, progress: 0.25) == [20, 10, 0])
    #expect(KaraokeSweep.revealedWidths(fragments, progress: 0.5) == [20, 40, 0])
    #expect(KaraokeSweep.revealedWidths(fragments, progress: 0.75) == [20, 60, 10])
    #expect(KaraokeSweep.revealedWidths(fragments, progress: 1) == fragments)
    #expect(KaraokeSweep.revealedWidths([48], progress: 0.25) == [12])
}

@Test func lyricPreviewPromotesUpcomingLineAsSoonAsPreviousLineEnds() throws {
    let parsed = try TTMLParser.parse("""
    <tt><body><p begin="1" end="3.15"><span begin="1" end="3">First</span></p>
    <p begin="3.2" end="4"><span begin="3.2" end="4">Second</span></p>
    <p begin="6" end="8">Third</p></body></tt>
    """)
    let timeline = LyricsTimeline(lines: parsed.lines)
    #expect(timeline.frame(at: 0).preview.current == nil)
    #expect(timeline.frame(at: 0).preview.next?.text == "First")
    #expect(timeline.frame(at: 2.9).preview.current?.text == "First")

    let gap = timeline.frame(at: 3)
    #expect(gap.current?.text == "First")
    #expect(gap.preview.current?.text == "Second")
    #expect(gap.preview.current?.segments.first?.progress(at: 3) == 0)
    #expect(gap.preview.next?.text == "Third")
    #expect(gap.preview.outgoing?.text == "First")
    #expect(gap.preview.transitionStart == 3)

    let singing = timeline.frame(at: 3.2)
    #expect(singing.current?.text == "Second")
    #expect(singing.preview.transitionStart == 3)
    let longGap = timeline.frame(at: 5)
    #expect(longGap.current == nil)
    #expect(longGap.preview.current?.text == "Third")
    #expect(longGap.preview.transitionStart == 4)

    let ending = timeline.frame(at: 8)
    #expect(ending.preview.current == nil)
    #expect(ending.preview.next == nil)
    #expect(ending.preview.outgoing?.text == "Third")
    #expect(ending.preview.transitionStart == 8)
}

@Test func lineOnlyKaraokeProgressWaitsForActualLineStart() {
    #expect(KaraokeSweep.lineProgress(at: 8, start: 10, end: 14) == 0)
    #expect(KaraokeSweep.lineProgress(at: 11.5, start: 10, end: 14) == 0.375)
    #expect(KaraokeSweep.lineProgress(at: 16, start: 10, end: 14) == 1)
    #expect(KaraokeSweep.lineProgress(at: 11, start: 10, end: 10) == nil)
    #expect(KaraokeSweep.lineProgress(at: 11, start: 10, end: .infinity) == nil)
}

@Test func cacheMatchesOneRomanizedFieldWithCorroboration() async throws {
    let fixture = try CacheFixture()
    defer { fixture.cleanup() }
    try fixture.insert(id: 1, body: response(catalogID: "657", artist: "Artist",
                                            title: "Yun Yu Feng", album: "Album"))
    let provider = AppleMusicCacheProvider(root: fixture.root)
    let track = TrackMetadata(title: "云与风", artist: "Artist", album: "Album", duration: 123)
    let result = try await provider.inspect(track: track)
    #expect(result.document != nil)
    #expect(result.inspection.matchReason.contains("romanized field"))

    let otherAlbum = TrackMetadata(title: "云与风", artist: "Artist", album: "Live Album", duration: 123)
    let otherDuration = TrackMetadata(title: "云与风", artist: "Artist", album: "Album", duration: 124)
    #expect(try await provider.inspect(track: otherAlbum).document == nil)
    #expect(try await provider.inspect(track: otherDuration).document == nil)
}

@Test func matchesVerifiedArtistAliasOnlyForSameCatalogRecording() async throws {
    let fixture = try CacheFixture()
    defer { fixture.cleanup() }
    for (id, catalog) in [(1, "934276542"), (2, "999999999")] {
        try fixture.insert(id: id, body: response(catalogID: catalog, artist: "Joshua Jin",
                                                 title: "虹之間", album: "I Believe 愛不離",
                                                 durationMillis: 246_388))
    }
    let track = TrackMetadata(title: "虹之间", artist: "金贵晟", album: "I Believe 爱不离", duration: 246.388)
    let provider = AppleMusicCacheProvider(root: fixture.root)
    let lookup = try await provider.inspect(track: track)
    #expect(lookup.document != nil)
    #expect(lookup.inspection.matchedTrack?.catalogID == "934276542")
    #expect(lookup.inspection.matchReason.contains("verified catalog artist alias"))
    #expect(lookup.inspection.candidates.first { $0.track.catalogID == "999999999" }?.differingFields == ["artist"])

    let alternate = TrackMetadata(title: "虹之间", artist: "金贵晟", album: "I Believe 爱不离", duration: 245)
    #expect(try await provider.inspect(track: alternate).document == nil)
}

@Test func floatingLyricsStylePreservesLineLayoutPreferences() throws {
    var style = FloatingLyricsStyle()
    let defaultHeight = style.panelHeight
    style.mainFontSize = 46
    style.nextFontSize = 21
    style.unsungOpacity = 0.4
    style.sungOpacity = 0.85
    style.mainColor = LyricsRGB(red: 0.2, green: 0.4, blue: 0.6)
    style.highlightColor = LyricsRGB(red: 0.3, green: 0.5, blue: 0.9)
    style.blurNextLine = false
    style.clickThrough = false
    style.glassBackground = true

    let restored = try JSONDecoder().decode(FloatingLyricsStyle.self, from: JSONEncoder().encode(style))
    #expect(restored == style)
    #expect(restored.panelHeight > defaultHeight)
    style.showsNextLine = false
    let singleLine = try JSONDecoder().decode(FloatingLyricsStyle.self, from: JSONEncoder().encode(style))
    #expect(!singleLine.showsNextLine)
    #expect(singleLine.nextFontSize == 21)
    #expect(singleLine.panelHeight < restored.panelHeight)
}

@Test func lyricTimelineFindsLongIntrosAndInterludesFromLastSungSegment() throws {
    let parsed = try TTMLParser.parse("""
    <tt><body>
      <p begin="6" end="15"><span begin="6" end="8">First</span></p>
      <p begin="19" end="21">Second</p>
      <p begin="22" end="24">Third</p>
    </body></tt>
    """)
    let timeline = LyricsTimeline(lines: parsed.lines, trackDuration: 40)
    #expect(timeline.frame(at: 0).preview.interlude == 0..<6)
    #expect(timeline.frame(at: 6).preview.interlude == nil)
    #expect(timeline.frame(at: 7).preview.interlude == nil)

    let gap = timeline.frame(at: 8)
    #expect(gap.current?.text == "First")
    #expect(gap.preview.interlude == 8..<19)
    #expect(gap.preview.current == nil)
    #expect(gap.preview.outgoing?.text == "First")
    #expect(gap.preview.next?.text == "Second")
    #expect(timeline.frame(at: 18.999).preview.interlude == 8..<19)

    let singing = timeline.frame(at: 19)
    #expect(singing.preview.interlude == nil)
    #expect(singing.preview.current?.text == "Second")
    #expect(singing.preview.transitionStart == 19)
    #expect(singing.preview.outgoing == nil)
    #expect(timeline.frame(at: 21.5).preview.interlude == nil)
    #expect(timeline.frame(at: 21.5).preview.current?.text == "Third")
    #expect(timeline.frame(at: 29).preview.interlude == nil)
}

@Test func lyricTimelineDoesNotInventInterludesForUntimedLyricsOrUnspecifiedLineEnds() throws {
    let parsed = try TTMLParser.parse("""
    <tt><body><p begin="2">First</p><p begin="17">Second</p></body></tt>
    """)
    let timeline = LyricsTimeline(lines: parsed.lines, trackDuration: 25)
    #expect(timeline.frame(at: 1).preview.interlude == nil)
    #expect(timeline.frame(at: 12).preview.interlude == nil)
    #expect(LyricsTimeline(lines: []).frame(at: 20).preview.interlude == nil)
}

@Test func splitOpacitiesInheritOldMainValueIndependently() throws {
    let current = try JSONEncoder().encode(FloatingLyricsStyle())
    var oldSettings = try #require(JSONSerialization.jsonObject(with: current) as? [String: Any])
    oldSettings["mainOpacity"] = 0.37
    oldSettings["nextOpacity"] = 0.19
    let oldData = try JSONSerialization.data(withJSONObject: oldSettings)
    var restored = try JSONDecoder().decode(FloatingLyricsStyle.self, from: oldData)
    #expect(restored.unsungOpacity == 0.37)
    #expect(restored.sungOpacity == 0.37)
    restored.sungOpacity = 0
    let reopened = try JSONDecoder().decode(FloatingLyricsStyle.self, from: JSONEncoder().encode(restored))
    #expect(reopened.sungOpacity == 0)
    #expect(reopened.unsungOpacity == 0.37)
    #expect(reopened.showsNextLine)
}

@Test func cacheNormalizesCatalogFormattingWithoutDiscardingThePlaybackVersion() async throws {
    let fixture = try CacheFixture()
    defer { fixture.cleanup() }
    try fixture.insert(id: 1, body: response(catalogID: "1639515853", artist: "慢熱的氣球",
                                            title: "在你的身邊(0.8x - 原版盛哲)",
                                            album: "在你的身邊(0.8x - 原版盛哲) - Single",
                                            durationMillis: 322_958))
    let provider = AppleMusicCacheProvider(root: fixture.root)
    let track = TrackMetadata(title: "在你的身边 (0.8x - 原版盛哲)", artist: "慢热的气球",
                              album: "在你的身边 (0.8x - 原版盛哲)", duration: 322.958)
    let result = try await provider.inspect(track: track)
    #expect(result.document != nil)
    #expect(result.inspection.matchedTrack?.catalogID == "1639515853")

    let other = TrackMetadata(title: "在你的身边 (0.9x - 原版盛哲)", artist: "慢热的气球",
                              album: track.album, duration: 322.958)
    #expect(try await provider.inspect(track: other).document == nil)
}

@Test func appleCatalogResolverRequiresUnambiguousRecordingAcrossStorefronts() async throws {
    let track = TrackMetadata(title: "在你的身边 (0.8x - 原版盛哲)", artist: "慢热的气球",
                              album: "在你的身边 (0.8x - 原版盛哲)", duration: 322.958)
    let chosen: [String: Any] = [
        "kind": "song", "trackId": 1639515853, "trackName": "在你的身邊(0.8x - 原版盛哲)",
        "artistName": "慢熱的氣球", "collectionName": "在你的身邊(0.8x - 原版盛哲) - Single",
        "trackTimeMillis": 322_958,
    ]
    var different = chosen
    different["trackName"] = "在你的身邊(0.9x - 原版盛哲)"
    different["trackId"] = 111
    let contents = try JSONSerialization.data(withJSONObject: ["results": [chosen, different]])
    let resolver = AppleCatalogIDResolver { request in
        #expect(request.url?.host == "itunes.apple.com")
        return contents
    }
    #expect(try await resolver.resolveID(for: track, storefront: "CN") == "1639515853")

    var duplicate = chosen
    duplicate["trackId"] = 222
    let ambiguous = try JSONSerialization.data(withJSONObject: ["results": [duplicate]])
    let second = AppleCatalogIDResolver { request in
        request.url?.query?.contains("country=tw") == true ? ambiguous : contents
    }
    #expect(try await second.resolveID(for: track, storefront: "CN") == nil)
}

@Test func nextLineDistancePersistsAndExpandsThePanel() throws {
    var style = FloatingLyricsStyle()
    let naturalHeight = style.panelHeight
    #expect(style.nextLineDistance > 24)
    style.nextLineDistance = 110
    let restored = try JSONDecoder().decode(FloatingLyricsStyle.self, from: JSONEncoder().encode(style))
    #expect(restored.nextLineDistance == 110)
    #expect(restored.panelHeight > naturalHeight)
}

@Test func floatingLyricsHideDelaysHaveIndependentDefaultsAndDeadlines() throws {
    // Settings from before 0.1.1 did not store either hide delay.
    let previousSettings = Data("""
        {
          "mainFontSize":25, "nextFontSize":16, "mainOpacity":1,
          "mainColor":{"red":0.82,"green":0.82,"blue":0.82},
          "blurNextLine":true,"clickThrough":true,"glassBackground":false
        }
        """.utf8)
    var style = try JSONDecoder().decode(FloatingLyricsStyle.self, from: previousSettings)
    let start = ContinuousClock.now
    #expect(style.hideDeadline(for: .paused, since: start) == nil)
    #expect(style.hideDeadline(for: .stopped, since: start) == start)
    style.pauseHideDelay = .fiveSeconds
    style.stopHideDelay = .never
    style = try JSONDecoder().decode(FloatingLyricsStyle.self, from: JSONEncoder().encode(style))
    #expect(style.hideDeadline(for: .paused, since: start) == start.advanced(by: .seconds(5)))
    #expect(style.hideDeadline(for: .stopped, since: start) == nil)
    #expect(style.hideDeadline(for: .playing, since: start) == nil)
    #expect(style.hideDeadline(for: .unavailable, since: start) == nil)
}

@Test func stoppedLyricsKeepAReadableFrameAfterTheFinalLine() throws {
    let parsed = try TTMLParser.parse("""
        <tt><body>
          <p begin="6" end="8">First</p>
          <p begin="19" end="21">Final</p>
        </body></tt>
        """)
    let timeline = LyricsTimeline(lines: parsed.lines, trackDuration: 30)
    #expect(timeline.previewWhenStopped(at: 7)?.current?.text == "First")
    #expect(timeline.previewWhenStopped(at: 12)?.interlude == 8..<19)
    #expect(timeline.frame(at: 30).preview.current == nil)
    let stopped = try #require(timeline.previewWhenStopped(at: 30))
    #expect(stopped.current?.text == "Final")
    #expect(stopped.transitionStart == nil)
    #expect(LyricsTimeline(lines: []).previewWhenStopped(at: 30) == nil)
}
