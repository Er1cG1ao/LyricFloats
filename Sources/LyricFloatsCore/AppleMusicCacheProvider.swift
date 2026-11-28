import CSQLite
import Foundation

public struct CacheIndexCounts: Sendable, Encodable {
    public let responses: Int
    public let lyricsKeys: Int
    public let syllableLyricsKeys: Int
}

public struct CacheCandidateEvidence: Sendable, Encodable {
    public let track: TrackMetadata
    public let differingFields: [String]
    public let hasTTML: Bool
}

public struct CacheInspection: Sendable {
    public let directory: String
    public let database: String
    public fileprivate(set) var databaseAvailability = "Unconfirmed"
    public fileprivate(set) var lookupStatus = "No track requested"
    public fileprivate(set) var schema: [String] = []
    public fileprivate(set) var databaseReadable = false
    public fileprivate(set) var indexedCount: Int?
    public fileprivate(set) var indexCounts: CacheIndexCounts?
    public fileprivate(set) var examinedBodies = 0
    public fileprivate(set) var scannedFiles = 0
    public fileprivate(set) var decodedResponses = 0
    public fileprivate(set) var candidates: [CacheCandidateEvidence] = []
    public fileprivate(set) var status = "Not inspected"
    public fileprivate(set) var matchReason = "No track requested"
    public fileprivate(set) var matchedTrack: TrackMetadata?
    public fileprivate(set) var parseStatus = "—"
    public fileprivate(set) var lyricsLocale: String?
    public fileprivate(set) var elapsed: TimeInterval = 0
    public fileprivate(set) var attemptCount = 1
    fileprivate var shouldRetry = false
    public fileprivate(set) var parseElapsed: TimeInterval?
    public fileprivate(set) var searchLimited = false
}

public struct CacheResult: Sendable {
    public let inspection: CacheInspection
    public let document: LyricsDocument?
    public let rawTTML: String?
}

public struct AppleMusicCacheProvider: LyricsProvider {
    public let root: URL
    private let chineseStyle: ChineseLyricsStyle
    private let candidateLimit = 180
    private let maxPayload = 8_000_000

    public init(root: URL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Caches/com.apple.Music", isDirectory: true),
                chineseStyle: ChineseLyricsStyle = .original) {
        self.root = root
        self.chineseStyle = chineseStyle
    }

    public func fetchLyrics(for track: TrackMetadata) async throws -> LyricsDocument? {
        try await inspect(track: track).document
    }

    public func inspect(track: TrackMetadata? = nil) async throws -> CacheResult {
        let worker = Task.detached(priority: .utility) { try scan(track: track) }
        return try await withTaskCancellationHandler {
            try await worker.value
        } onCancel: {
            worker.cancel()
        }
    }

    /// Each delay is relative to the preceding attempt. An explicit inspection remains a single read.
    public func inspectWaitingForLyrics(for track: TrackMetadata,
                                       delays: [Duration] = [.seconds(1), .seconds(2), .seconds(4)]) async throws -> CacheResult {
        let started = ContinuousClock.now
        var result = try await inspect(track: track)
        var count = 1
        for delay in delays {
            guard result.inspection.shouldRetry else { break }
            try await Task.sleep(for: delay)
            try Task.checkCancellation()
            result = try await inspect(track: track)
            count += 1
        }
        var report = result.inspection
        report.attemptCount = count
        report.elapsed = started.duration(to: .now).secondsDouble
        return CacheResult(inspection: report, document: result.document, rawTTML: result.rawTTML)
    }

    private func scan(track: TrackMetadata?) throws -> CacheResult {
        let database = root.appendingPathComponent("Cache.db")
        let wal = root.appendingPathComponent("Cache.db-wal")
        let journal = root.appendingPathComponent("Cache.db-journal")
        let started = ContinuousClock.now
        for _ in 0..<2 {
            let before = [fileStamp(database), fileStamp(wal), fileStamp(journal)]
            let result = try scanOnce(track: track, snapshotWAL: (before[1]?.bytes ?? 0) > 0,
                                      rollbackJournal: (before[2]?.bytes ?? 0) > 0)
            if before == [fileStamp(database), fileStamp(wal), fileStamp(journal)] {
                var report = result.inspection
                report.elapsed = started.duration(to: .now).secondsDouble
                return CacheResult(inspection: report, document: result.document, rawTTML: result.rawTTML)
            }
        }
        var report = CacheInspection(directory: root.path, database: database.path)
        report.status = "Cache changed during both inspections · retry"
        report.shouldRetry = track != nil
        report.lookupStatus = "Inconclusive"
        report.elapsed = started.duration(to: .now).secondsDouble
        return CacheResult(inspection: report, document: nil, rawTTML: nil)
    }

    private struct FileStamp: Equatable {
        let inode: UInt64?
        let bytes: UInt64?
        let modified: Date?
    }

    private func fileStamp(_ url: URL) -> FileStamp? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else { return nil }
        return FileStamp(inode: (attributes[.systemFileNumber] as? NSNumber)?.uint64Value,
                         bytes: (attributes[.size] as? NSNumber)?.uint64Value,
                         modified: attributes[.modificationDate] as? Date)
    }

    private func scanOnce(track: TrackMetadata?, snapshotWAL: Bool, rollbackJournal: Bool) throws -> CacheResult {
        let database = root.appendingPathComponent("Cache.db")
        let files = root.appendingPathComponent("fsCachedData", isDirectory: true)
        var report = CacheInspection(directory: root.path, database: database.path)
        var matches: [String: Match] = [:]
        var seenFiles = Set<UUID>()
        let identity = track.map(Identity.init)
        report.lookupStatus = track == nil ? "No track requested" : "Miss within search scope"
        report.matchReason = track == nil ? "No track requested" : "No matching readable lyrics response in search scope"

        func complete(document: LyricsDocument? = nil, raw: String? = nil) -> CacheResult {
            CacheResult(inspection: report, document: document, rawTTML: raw)
        }

        func consume(_ data: Data) {
            report.examinedBodies += 1
            guard let identity, let response = try? JSONDecoder().decode(Response.self, from: data) else { return }
            report.decodedResponses += 1
            for song in response.data {
                let candidate = song.metadata
                let differences = identity.differences(from: candidate)
                let tt = song.relationships?.lyrics?.data.lazy.compactMap {
                    $0.attributes.ttmlLocalizations?.variant(for: chineseStyle)
                }.first
                if let existing = report.candidates.firstIndex(where: { $0.track == candidate }) {
                    if tt != nil, !report.candidates[existing].hasTTML {
                        report.candidates[existing] = CacheCandidateEvidence(track: candidate, differingFields: differences, hasTTML: true)
                    }
                } else {
                    report.candidates.append(CacheCandidateEvidence(track: candidate, differingFields: differences, hasTTML: tt != nil))
                    report.candidates.sort { $0.differingFields.count < $1.differingFields.count }
                    if report.candidates.count > 12 { report.candidates.removeLast() }
                }
                guard differences.isEmpty, let id = candidate.catalogID, !id.isEmpty else { continue }
                if matches[id]?.ttml == nil {
                    matches[id] = Match(song: candidate, reason: identity.matchReason(for: candidate), ttml: tt)
                }
            }
        }

        func consumeFile(_ url: URL) {
            guard let id = UUID(uuidString: url.lastPathComponent), seenFiles.insert(id).inserted,
                  let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
                  values.isRegularFile == true, values.isSymbolicLink != true,
                  let size = values.fileSize, size > 0, size <= maxPayload,
                  let handle = try? FileHandle(forReadingFrom: url) else { return }
            defer { try? handle.close() }
            report.scannedFiles += 1
            if let data = try? handle.read(upToCount: maxPayload + 1), data.count <= maxPayload {
                consume(data)
            }
        }

        var db: OpaquePointer?
        var snapshotDirectory: URL?
        defer {
            if let db { sqlite3_close(db) }
            if let snapshotDirectory { try? FileManager.default.removeItem(at: snapshotDirectory) }
        }
        var opened = SQLITE_CANTOPEN
        do {
            let readableDatabase: URL
            if rollbackJournal {
                throw SQLiteFailure(code: SQLITE_BUSY)
            } else if snapshotWAL {
                // SQLite may modify the source -shm file when reading WAL. Give it a
                // private copy of the database and WAL so Music's files stay untouched.
                let directory = try makeSnapshot(of: database)
                snapshotDirectory = directory
                readableDatabase = directory.appendingPathComponent(database.lastPathComponent)
            } else {
                readableDatabase = database
            }
            let uri = readableDatabase.absoluteString + (snapshotWAL ? "?mode=ro" : "?mode=ro&immutable=1")
            opened = sqlite3_open_v2(uri, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as SQLiteFailure {
            report.status = "SQLite \(error.code) · rollback journal present"
        } catch {
            report.status = "Private WAL snapshot unavailable"
        }
        if opened == SQLITE_OK, let db {
            report.databaseAvailability = "Present"
            sqlite3_busy_timeout(db, 180)
            do {
                try rows(db, "PRAGMA mmap_size = 0") { _ in }
                var tableNames: [String] = []
                try rows(db, "SELECT name FROM sqlite_schema WHERE type = 'table' ORDER BY name LIMIT 48") { row in
                    if let name = sqlite3_column_text(row, 0) { tableNames.append(String(cString: name)) }
                }
                let tables: [(String, String)] = [
                    ("cfurl_cache_response", "PRAGMA table_info(cfurl_cache_response)"),
                    ("cfurl_cache_receiver_data", "PRAGMA table_info(cfurl_cache_receiver_data)"),
                ]
                var columns: [String: Set<String>] = [:]
                for (table, query) in tables {
                    try rows(db, query) { row in
                        if let name = sqlite3_column_text(row, 1) { columns[table, default: []].insert(String(cString: name)) }
                    }
                }
                report.databaseReadable = true
                report.schema = tableNames.isEmpty ? [] : ["Tables: " + tableNames.joined(separator: ", ")]
                report.schema += tables.compactMap { table, _ in
                    columns[table].map { "\(table) [\($0.sorted().joined(separator: ", "))]" }
                }
                report.status = report.schema.isEmpty ? "Accessible (empty schema)" : "Accessible"
                let response = columns["cfurl_cache_response", default: []]
                let receiver = columns["cfurl_cache_receiver_data", default: []]
                if response.contains("request_key") {
                    // Count categories only. Request URLs and headers stay out of diagnostics.
                    let countKeys = """
                        SELECT count(*),
                               count(CASE WHEN request_key LIKE '%lyrics%' THEN 1 END),
                               count(CASE WHEN request_key LIKE '%syllable-lyrics%' THEN 1 END)
                        FROM cfurl_cache_response
                        """
                    try rows(db, countKeys) { row in
                        report.indexCounts = CacheIndexCounts(responses: Int(sqlite3_column_int64(row, 0)),
                            lyricsKeys: Int(sqlite3_column_int64(row, 1)),
                            syllableLyricsKeys: Int(sqlite3_column_int64(row, 2)))
                    }
                }
                if response.isSuperset(of: ["entry_ID", "request_key", "time_stamp"]),
                   receiver.isSuperset(of: ["entry_ID", "isDataOnFS", "receiver_data"]) {
                    let from = """
                        FROM cfurl_cache_response AS r
                        JOIN cfurl_cache_receiver_data AS d ON d.entry_ID = r.entry_ID
                        WHERE r.request_key LIKE '%syllable-lyrics%'
                        """
                    try rows(db, "SELECT count(*) " + from) { row in
                        report.indexedCount = Int(sqlite3_column_int64(row, 0))
                    }
                    report.searchLimited = (report.indexedCount ?? 0) > candidateLimit
                    if track != nil {
                        let query = """
                            SELECT d.isDataOnFS, d.receiver_data
                            \(from) AND length(d.receiver_data) <= \(maxPayload)
                            ORDER BY r.time_stamp DESC LIMIT \(candidateLimit)
                            """
                        try rows(db, query) { row in
                            let count = Int(sqlite3_column_bytes(row, 1))
                            guard count > 0, let pointer = sqlite3_column_blob(row, 1) else { return }
                            let payload = Data(bytes: pointer, count: count)
                            switch sqlite3_column_int(row, 0) {
                            case 0: consume(payload)
                            case 1:
                                if let name = String(data: payload, encoding: .utf8), UUID(uuidString: name) != nil {
                                    consumeFile(files.appendingPathComponent(name, isDirectory: false))
                                }
                            default: break
                            }
                        }
                    }
                } else {
                    report.status += " · unsupported CFNetwork schema"
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch let error as SQLiteFailure {
                report.status = "SQLite \(error.code) · \(error.message)"
            }
        } else {
            if FileManager.default.fileExists(atPath: database.path) {
                report.databaseAvailability = "Present"
            } else if FileManager.default.isReadableFile(atPath: root.path) {
                report.databaseAvailability = "Missing or inaccessible"
            }
            if report.status == "Not inspected" { report.status = "SQLite open failed (\(opened))" }
        }

        if track != nil, !matches.values.contains(where: { $0.ttml != nil }) {
            let keys: [URLResourceKey] = [.contentModificationDateKey, .isRegularFileKey]
            do {
                let urls = try FileManager.default.contentsOfDirectory(at: files, includingPropertiesForKeys: keys,
                                                                     options: .skipsHiddenFiles)
                let recent = urls.compactMap { url -> (URL, Date)? in
                    guard UUID(uuidString: url.lastPathComponent) != nil,
                          let values = try? url.resourceValues(forKeys: Set(keys)),
                          values.isRegularFile == true else { return nil }
                    return (url, values.contentModificationDate ?? .distantPast)
                }.sorted { $0.1 > $1.1 }
                report.searchLimited = report.searchLimited || recent.count > candidateLimit
                for (url, _) in recent.prefix(candidateLimit) {
                    try Task.checkCancellation()
                    consumeFile(url)
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                report.status += " · data files unavailable"
            }
        }

        guard let track else { return complete() }
        guard matches.count <= 1 else {
            report.lookupStatus = "Ambiguous"
            report.matchReason = "Ambiguous: \(matches.count) cached identities matched"
            return complete()
        }
        guard let match = matches.values.first else {
            report.shouldRetry = report.indexedCount != nil
            if report.indexedCount == nil {
                report.lookupStatus = "Inconclusive · index unavailable"
            } else if report.searchLimited {
                report.lookupStatus = "Miss in truncated search"
            }
            return complete()
        }
        report.lookupStatus = "Matched cached response"
        report.matchedTrack = match.song
        report.matchReason = match.reason
        guard let ttml = match.ttml else {
            report.shouldRetry = report.indexedCount != nil
            report.parseStatus = "Matching response has no supported TTML"
            return complete()
        }
        report.lyricsLocale = ttml.locale
        try Task.checkCancellation()
        let parseStart = ContinuousClock.now
        do {
            let parsed = try TTMLParser.parse(ttml.text)
            report.parseElapsed = parseStart.duration(to: .now).secondsDouble
            guard parsed.lines.contains(where: { $0.role == .primary }) else {
                report.parseStatus = "TTML has no primary lyric lines"
                return complete(raw: ttml.text)
            }
            report.lookupStatus = "Hit · parsed TTML"
            report.parseStatus = "Parsed"
            let displayTrack = track.title.isEmpty ? match.song : track
            let display = chineseStyle.display(parsed, locale: ttml.locale, track: displayTrack)
            return complete(document: LyricsDocument(track: track, source: .appleMusicCache, parsed: display), raw: ttml.text)
        } catch {
            report.parseElapsed = parseStart.duration(to: .now).secondsDouble
            report.parseStatus = "TTML rejected"
            return complete(raw: ttml.text)
        }
    }

    private func makeSnapshot(of database: URL) throws -> URL {
        let manager = FileManager.default
        let wal = database.deletingLastPathComponent().appendingPathComponent(database.lastPathComponent + "-wal")
        let limit: UInt64 = 256 * 1024 * 1024
        var remaining = limit
        for source in [database, wal] {
            let values = try source.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
            guard values.isRegularFile == true, values.isSymbolicLink != true,
                  let size = values.fileSize, size > 0, UInt64(size) <= remaining else {
                throw CocoaError(.fileReadTooLarge)
            }
            remaining -= UInt64(size)
        }

        let directory = manager.temporaryDirectory.appendingPathComponent("LyricFloats-WAL-" + UUID().uuidString)
        try manager.createDirectory(at: directory, withIntermediateDirectories: false,
                                    attributes: [.posixPermissions: 0o700])
        do {
            for source in [database, wal] {
                try Task.checkCancellation()
                try manager.copyItem(at: source, to: directory.appendingPathComponent(source.lastPathComponent))
            }
            return directory
        } catch {
            try? manager.removeItem(at: directory)
            throw error
        }
    }

    private struct SQLiteFailure: Error {
        let code: Int32
        var message: String { String(cString: sqlite3_errstr(code)) }
    }

    private func rows(_ db: OpaquePointer, _ sql: String, body: (OpaquePointer) -> Void) throws {
        var statement: OpaquePointer?
        let prepared = sqlite3_prepare_v2(db, sql, -1, &statement, nil)
        guard prepared == SQLITE_OK, let statement else { throw SQLiteFailure(code: prepared) }
        defer { sqlite3_finalize(statement) }
        while true {
            try Task.checkCancellation()
            let status = sqlite3_step(statement)
            if status == SQLITE_DONE { return }
            guard status == SQLITE_ROW else { throw SQLiteFailure(code: status) }
            body(statement)
        }
    }
}

private struct Match {
    let song: TrackMetadata
    let reason: String
    let ttml: Localizations.Variant?
}

private struct Identity {
    let track: TrackMetadata
    let key: [String]
    let simplifiedKey: [String]

    init(_ track: TrackMetadata) {
        self.track = track
        key = catalogMetadataKey(track)
        simplifiedKey = key.map(simplifyHan)
    }

    func matchReason(for candidate: TrackMetadata) -> String {
        if track.catalogID != nil { return "Exact catalog ID" }
        let fields = catalogMetadataKey(candidate)
        let reason = "Metadata only: title + artist + album + duration within 2 s"
        if key == fields { return reason }
        if simplifiedKey == fields.map(simplifyHan) { return reason + " · simplified/traditional normalization" }
        if isVerifiedArtistAlias(catalogID: candidate.catalogID, candidateArtist: fields[1]) {
            return "Metadata: verified catalog artist alias + title + album + duration within 0.5 s"
        }
        return "Metadata: one romanized field + two matching fields + duration within 0.5 s"
    }

    func differences(from candidate: TrackMetadata) -> [String] {
        if let expected = track.catalogID {
            return candidate.catalogID == expected ? [] : ["catalog ID"]
        }

        let metadata = catalogMetadataKey(candidate)
        let fields = ["title", "artist", "album"]
        let mismatches = fields.indices.filter { index in
            let sameText = key[index] == metadata[index] || simplifiedKey[index] == simplifyHan(metadata[index])
            return key[index].isEmpty || !sameText
        }
        var differences = mismatches.map { fields[$0] }
        let durationDelta = abs(candidate.duration - track.duration)
        if mismatches.count == 1, let index = mismatches.first,
           track.duration > 0, candidate.duration > 0, durationDelta <= 0.5 {
            let verifiedAlias = index == 1 && isVerifiedArtistAlias(catalogID: candidate.catalogID,
                                                                  candidateArtist: metadata[index])
            if verifiedAlias || sameRomanization(at: index, candidate: metadata[index]) {
                differences.removeAll()
            }
        }
        if track.duration <= 0 || candidate.duration <= 0 || durationDelta > 2 {
            differences.append("duration")
        }
        if candidate.catalogID?.isEmpty != false { differences.append("missing catalog ID") }
        return differences
    }

    private func isVerifiedArtistAlias(catalogID: String?, candidateArtist: String) -> Bool {
        // Apple lists recording 934276542 as 金贵晟 in China and Joshua Jin in the US.
        guard catalogID == "934276542" else { return false }
        return Set([simplifiedKey[1], simplifyHan(candidateArtist)]) == ["金贵晟", "joshua jin"]
    }

    private func sameRomanization(at index: Int, candidate: String) -> Bool {
        guard hasEastAsianScript(key[index]) != hasEastAsianScript(candidate),
              let reading = romanizedKey(simplifiedKey[index]) else { return false }
        return reading == romanizedKey(simplifyHan(candidate))
    }
}

func catalogMetadataKey(_ track: TrackMetadata) -> [String] {
    func normalized(_ value: String) -> String {
        value.precomposedStringWithCanonicalMapping
            .folding(options: [.caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .replacingOccurrences(of: " (", with: "(")
            .replacingOccurrences(of: "( ", with: "(")
            .replacingOccurrences(of: " )", with: ")")
    }

    var album = normalized(track.album ?? "")
    if album.hasSuffix(" - single") {
        album.removeLast(" - single".count)
    }
    return [normalized(track.title), normalized(track.artist), album]
}

func hasEastAsianScript(_ value: String) -> Bool {
    value.unicodeScalars.contains {
        (0x3040...0x30FF).contains($0.value) || (0x3400...0x9FFF).contains($0.value) ||
        (0xAC00...0xD7AF).contains($0.value) || (0x20000...0x323AF).contains($0.value)
    }
}

private func romanizedKey(_ value: String) -> String? {
    let latin = value.applyingTransform(.toLatin, reverse: false) ?? value
    let key = latin.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        .filter { $0.isLetter || $0.isNumber }
    return key.count >= 3 && key.utf8.allSatisfy { $0 < 128 } ? key : nil
}

func simplifyHan(_ value: String) -> String {
    guard value.unicodeScalars.contains(where: {
        (0x3400...0x9FFF).contains($0.value) || (0x20000...0x323AF).contains($0.value)
    }) else { return value }
    return value.applyingTransform(StringTransform("Traditional-Simplified"), reverse: false) ?? value
}

private struct Response: Decodable {
    let data: [Song]
}

private struct Song: Decodable {
    let id: String?
    let attributes: Attributes
    let relationships: Relationships?

    var metadata: TrackMetadata {
        TrackMetadata(catalogID: id, title: attributes.name, artist: attributes.artistName,
                      album: attributes.albumName, duration: Double(attributes.durationInMillis ?? 0) / 1000)
    }

    struct Attributes: Decodable {
        let name: String
        let artistName: String
        let albumName: String?
        let durationInMillis: Int?
    }

    struct Relationships: Decodable {
        let lyrics: Relationship?
        enum CodingKeys: String, CodingKey { case lyrics = "syllable-lyrics" }
    }

    struct Relationship: Decodable {
        let data: [Lyric]
    }

    struct Lyric: Decodable {
        let attributes: Attributes
        struct Attributes: Decodable {
            let ttmlLocalizations: Localizations?
        }
    }
}

private struct Localizations: Decodable {
    struct Variant {
        let text: String
        let locale: String?
    }

    let rawXML: String?
    let map: [String: String]

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let raw = try? container.decode(String.self) {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{FEFF}")))
            if trimmed.hasPrefix("<") {
                rawXML = trimmed
                map = [:]
                return
            }
            map = (try? JSONDecoder().decode([String: String].self, from: Data(raw.utf8))) ?? [:]
        } else {
            map = (try? container.decode([String: String].self)) ?? [:]
        }
        rawXML = nil
    }

    func variant(for style: ChineseLyricsStyle) -> Variant? {
        if let rawXML { return Variant(text: rawXML, locale: nil) }
        let valid = map.keys.sorted().filter { key in
            map[key]?.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("<") == true
        }
        let selected = Locale.preferredLanguages.lazy.compactMap { preference -> String? in
            let parts = ChineseLyricsStyle.components(preference)
            if let exact = valid.first(where: { ChineseLyricsStyle.components($0) == parts }) {
                return exact
            }
            return valid.first { ChineseLyricsStyle.components($0).first == parts.first }
        }.first ?? valid.first
        guard let selected else { return nil }
        let key = style.preferredVariant(for: selected, among: valid) ?? selected
        return map[key].map { Variant(text: $0, locale: key) }
    }
}
