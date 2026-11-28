import Foundation

public struct RememberedCatalogMatches: Codable, Sendable {
    private struct Entry: Codable, Sendable {
        let playbackTrack: TrackMetadata
        let catalogID: String
    }

    private var entries: [String: Entry] = [:]

    public init() {}

    public func catalogID(for playbackTrack: TrackMetadata) -> String? {
        guard let id = playbackTrack.id, let entry = entries[id],
              entry.playbackTrack == playbackTrack else { return nil }
        return entry.catalogID
    }

    @discardableResult
    public mutating func record(playbackTrack: TrackMetadata, matchedTrack: TrackMetadata) -> Bool {
        guard let id = playbackTrack.id, !id.isEmpty, let catalogID = matchedTrack.catalogID,
              CatalogSongID.parse(catalogID) == catalogID,
              playbackTrack.duration > 0, matchedTrack.duration > 0,
              abs(playbackTrack.duration - matchedTrack.duration) <= 2 else { return false }
        if catalogID == self.catalogID(for: playbackTrack) { return false }
        entries[id] = Entry(playbackTrack: playbackTrack, catalogID: catalogID)
        return true
    }
}
