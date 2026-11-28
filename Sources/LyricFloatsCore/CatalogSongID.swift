import Foundation

public enum CatalogSongID {
    public static func parse(_ input: String) -> String? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if isNumericID(text) { return text }
        guard let url = URLComponents(string: text),
              url.scheme?.lowercased() == "https", url.host?.lowercased() == "music.apple.com",
              url.user == nil, url.password == nil, url.port == nil else { return nil }
        let path = url.path.split(separator: "/")
        if path.count > 2, path[1] == "album" {
            let ids = url.queryItems?.filter { $0.name == "i" } ?? []
            guard ids.count == 1, let id = ids.first?.value, isNumericID(id) else { return nil }
            return id
        }
        if path.count > 2, path[1] == "song", let last = path.last, isNumericID(String(last)) {
            return String(last)
        }
        return nil
    }

    private static func isNumericID(_ text: String) -> Bool {
        (1...20).contains(text.utf8.count) && text.utf8.allSatisfy { (48...57).contains($0) }
    }
}
