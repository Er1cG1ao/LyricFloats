import Foundation

public enum ChineseLyricsStyle: String, CaseIterable, Sendable {
    case original, simplified, traditional

    public var title: String {
        switch self {
        case .original: "原始"
        case .simplified: "简体中文"
        case .traditional: "繁體中文"
        }
    }

    func preferredVariant(for language: String, among keys: [String]) -> String? {
        guard self != .original, Self.isChinese(language) else { return nil }
        let targetScript = self == .simplified ? "hans" : "hant"
        let regions: Set<Substring> = self == .simplified ? ["cn", "sg"] : ["tw", "hk", "mo"]
        func usesTargetScript(_ key: String) -> Bool {
            let parts = Self.components(key)
            guard parts.first == "zh" else { return false }
            if let script = parts.dropFirst().first(where: { $0 == "hans" || $0 == "hant" }) {
                return script == targetScript
            }
            return parts.dropFirst().contains(where: { regions.contains($0) })
        }
        return keys.contains(language) && usesTargetScript(language) ? language : keys.first(where: usesTargetScript)
    }

    static func components(_ tag: String) -> [Substring] {
        tag.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" })
    }

    private static func isChinese(_ tag: String) -> Bool { components(tag).first == "zh" }

    func display(_ parsed: ParsedLyrics, locale: String?, track: TrackMetadata) -> ParsedLyrics {
        guard self != .original else { return parsed }
        let primaryLines = parsed.lines.lazy.filter { $0.role == .primary }
        let hasKanaOrHangul = primaryLines.contains { Self.hasKanaOrHangul($0.text) }
        // Some cached TTML strings lack a locale. Use Han in track metadata only as a fallback.
        let inferredChinese = locale == nil && Self.hasHan(track.title)
            && !Self.hasKanaOrHangul(track.title) && !hasKanaOrHangul
        let transform = StringTransform(self == .simplified ? "Traditional-Simplified" : "Simplified-Traditional")
        let lines = parsed.lines.map { line in
            let language = line.language ?? locale
            let canInfer = line.role == .primary || line.role == .background
            let isChinese = language.map(Self.isChinese) ?? (canInfer && inferredChinese)
            guard isChinese, Self.hasHan(line.text),
                  let text = line.text.applyingTransform(transform, reverse: false), text != line.text else { return line }
            return line.replacingDisplayText(text) ?? line
        }
        return ParsedLyrics(timingPrecision: parsed.timingPrecision, lines: lines, warnings: parsed.warnings)
    }

    private static func hasHan(_ text: String) -> Bool {
        text.unicodeScalars.contains {
            (0x3400...0x9FFF).contains($0.value) || (0x20000...0x323AF).contains($0.value)
        }
    }

    private static func hasKanaOrHangul(_ text: String) -> Bool {
        text.unicodeScalars.contains {
            (0x3040...0x30FF).contains($0.value) || (0x31F0...0x31FF).contains($0.value) ||
            (0xFF66...0xFF9F).contains($0.value) || (0x1100...0x11FF).contains($0.value) ||
            (0x3130...0x318F).contains($0.value) || (0xAC00...0xD7AF).contains($0.value)
        }
    }
}

private extension LyricLine {
    func replacingDisplayText(_ displayText: String) -> LyricLine? {
        var displaySegments: [LyricSegment] = []
        if !segments.isEmpty {
            let source = graphemeOffsets(in: text)
            let display = graphemeOffsets(in: displayText)
            guard source.count == display.count else { return nil }
            let offsets = Dictionary(uniqueKeysWithValues: zip(source, display))
            for segment in segments {
                guard let start = offsets[segment.utf16Range.lowerBound],
                      let end = offsets[segment.utf16Range.upperBound],
                      let range = Range(NSRange(location: start, length: end - start), in: displayText) else { return nil }
                displaySegments.append(LyricSegment(text: String(displayText[range]), utf16Range: start..<end,
                                                    startTime: segment.startTime, endTime: segment.endTime))
            }
        }
        return LyricLine(startTime: startTime, endTime: endTime, text: displayText, segments: displaySegments,
                         role: role, agent: agent, key: key, language: language)
    }

    func graphemeOffsets(in text: String) -> [Int] {
        var offsets = [0]
        for character in text {
            offsets.append((offsets.last ?? 0) + String(character).utf16.count)
        }
        return offsets
    }
}
