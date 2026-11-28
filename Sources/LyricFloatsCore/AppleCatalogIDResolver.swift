import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public actor AppleCatalogIDResolver {
    private let load: @Sendable (URLRequest) async throws -> Data
    private var lastMatch: (track: TrackMetadata, id: String)?
    private var requests: [ContinuousClock.Instant] = []

    public init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForRequest = 4
        configuration.timeoutIntervalForResource = 5
        let session = URLSession(configuration: configuration)
        self.load = { request in
            let (data, response) = try await session.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            return data
        }
    }

    init(load: @escaping @Sendable (URLRequest) async throws -> Data) {
        self.load = load
    }

    public func resolveID(for track: TrackMetadata, storefront: String? = Locale.current.region?.identifier) async throws -> String? {
        if let lastMatch, lastMatch.track == track { return lastMatch.id }
        let key = catalogMetadataKey(track).map(simplifyHan)
        guard key.allSatisfy({ !$0.isEmpty }), track.duration > 0 else { return nil }

        var storefronts: [String] = []
        let alternate = hasEastAsianScript(track.title + track.artist) ? ["us", "tw", "cn"] : ["us"]
        for value in [storefront?.lowercased()].compactMap({ $0 }) + alternate {
            guard value.utf8.count == 2, value.utf8.allSatisfy({ (97...122).contains($0) }),
                  !storefronts.contains(value) else { continue }
            storefronts.append(value)
        }

        var ids = Set<String>()
        for region in storefronts.prefix(3) {
            try Task.checkCancellation()
            var search = URLComponents()
            search.scheme = "https"
            search.host = "itunes.apple.com"
            search.path = "/search"
            search.queryItems = [
                URLQueryItem(name: "term", value: "\(track.title) \(track.artist)"),
                URLQueryItem(name: "country", value: region),
                URLQueryItem(name: "entity", value: "song"),
                URLQueryItem(name: "limit", value: "25"),
            ]
            guard let url = search.url else { continue }
            let now = ContinuousClock.now
            requests.removeAll { $0.duration(to: now) >= .seconds(60) }
            guard requests.count < 18 else { return nil }
            requests.append(now)

            guard let data = try? await load(URLRequest(url: url)),
                  let response = try? JSONDecoder().decode(Response.self, from: data) else {
                try Task.checkCancellation()
                continue
            }
            for record in response.results {
                guard let candidate = record.track, let id = candidate.catalogID,
                      abs(candidate.duration - track.duration) <= 0.5,
                      catalogMetadataKey(candidate).map(simplifyHan) == key else { continue }
                ids.insert(id)
            }
            if ids.count > 1 { return nil }
        }

        try Task.checkCancellation()
        guard let id = ids.first else { return nil }
        lastMatch = (track, id)
        return id
    }

    private struct Response: Decodable {
        let results: [Song]
    }

    private struct Song: Decodable {
        let kind: String?
        let trackId: Int64?
        let trackName: String?
        let artistName: String?
        let collectionName: String?
        let trackTimeMillis: Int?

        var track: TrackMetadata? {
            guard kind == "song", let trackId, trackId > 0,
                  let trackName, let artistName, let trackTimeMillis, trackTimeMillis > 0 else { return nil }
            return TrackMetadata(catalogID: String(trackId), title: trackName, artist: artistName,
                                 album: collectionName, duration: Double(trackTimeMillis) / 1000)
        }
    }
}
