import Foundation

public struct TrackMetadata: Sendable, Equatable, Codable {
    public let id: String?
    public let catalogID: String?
    public let title: String
    public let artist: String
    public let album: String?
    public let duration: TimeInterval

    public init(id: String? = nil, catalogID: String? = nil, title: String, artist: String,
                album: String?, duration: TimeInterval) {
        self.id = id
        self.catalogID = catalogID
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
    }
}

public enum PlaybackState: String, Sendable, Codable {
    case playing, paused, stopped, unavailable
}

public struct PlaybackSample: Sendable {
    public let track: TrackMetadata?
    public let position: TimeInterval
    public let state: PlaybackState
    public let rate: Double
    public let capturedAt: ContinuousClock.Instant

    public init(track: TrackMetadata?, position: TimeInterval, state: PlaybackState,
                rate: Double = 1, capturedAt: ContinuousClock.Instant) {
        self.track = track
        self.position = position
        self.state = state
        self.rate = rate
        self.capturedAt = capturedAt
    }

    public func estimated(at instant: ContinuousClock.Instant) -> TimeInterval {
        let elapsed = max(0, capturedAt.duration(to: instant).secondsDouble)
        let current = position + (state == .playing ? elapsed * rate : 0)
        return min(max(0, current), (track?.duration ?? 0) > 0 ? track?.duration ?? current : .infinity)
    }
}

public struct PlaybackClock: Sendable {
    public private(set) var anchor: PlaybackSample?
    public init() {}

    @discardableResult
    public mutating func accept(_ sample: PlaybackSample, threshold: TimeInterval,
                                force: Bool = false) -> TimeInterval? {
        let comparable = anchor?.track == sample.track && anchor?.state == sample.state
        let drift = comparable ? anchor.map { sample.position - $0.estimated(at: sample.capturedAt) } : nil
        if force || !comparable || anchor?.rate != sample.rate ||
            abs(drift ?? .infinity) >= max(0, threshold) {
            anchor = sample
        }
        return drift
    }
}

public extension Duration {
    var secondsDouble: Double {
        Double(components.seconds) + Double(components.attoseconds) / 1e18
    }
}

public enum TimingPrecision: String, Sendable {
    case syllable, word, segment, line, unsynchronized
}

public enum LyricRole: String, Sendable {
    case primary, background, translation, romanization
}

public struct LyricSegment: Sendable, Equatable {
    public let text: String
    public let utf16Range: Range<Int>
    public let startTime: TimeInterval
    public let endTime: TimeInterval

    public func progress(at time: TimeInterval) -> Double {
        min(1, max(0, (time - startTime) / (endTime - startTime)))
    }
}

public struct LyricLine: Sendable, Equatable {
    public let startTime: TimeInterval?
    public let endTime: TimeInterval?
    public let text: String
    public let segments: [LyricSegment]
    public let role: LyricRole
    public let agent: String?
    public let key: String?
    public let language: String?
}

public struct LyricsDocument: Sendable {
    public let track: TrackMetadata
    public let source: LyricsSource
    public let parsed: ParsedLyrics

    public init(track: TrackMetadata, source: LyricsSource, parsed: ParsedLyrics) {
        self.track = track
        self.source = source
        self.parsed = parsed
    }
}

public enum LyricsSource: String, Sendable {
    case appleMusicCache = "Apple Music · local cache"
    case syntheticFixture = "Synthetic fixture"
}

public protocol LyricsProvider: Sendable {
    func fetchLyrics(for track: TrackMetadata) async throws -> LyricsDocument?
}

public struct ParsedLyrics: Sendable {
    public let timingPrecision: TimingPrecision
    public let lines: [LyricLine]
    public let warnings: [String]
}
