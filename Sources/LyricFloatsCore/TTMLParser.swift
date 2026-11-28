import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

public enum TTMLFailure: Error, Sendable {
    case invalidDocument(line: Int)
    case unsupportedDocument
}

public enum TTMLParser {
    public enum TimingMode: Sendable {
        case appleMediaTimeline
        case parentRelative
    }

    public static func parse(_ xml: String, timing: TimingMode = .appleMediaTimeline) throws -> ParsedLyrics {
        guard xml.utf8.count <= 4_000_000, !xml.contains("<!DOCTYPE") else {
            throw TTMLFailure.unsupportedDocument
        }
        let delegate = Reader(timing: timing)
        let parser = XMLParser(data: Data(xml.utf8))
        parser.shouldProcessNamespaces = true
        parser.shouldResolveExternalEntities = false
        parser.delegate = delegate
        guard parser.parse(), parser.parserError == nil, delegate.valid, delegate.frames.isEmpty else {
            throw TTMLFailure.invalidDocument(line: parser.lineNumber)
        }
        return delegate.result
    }
}

private final class Reader: NSObject, XMLParserDelegate {
    struct Interval {
        let start: Double?
        let end: Double?
    }

    final class Line {
        let interval: Interval
        let role: LyricRole
        let agent: String?
        let key: String?
        let language: String?
        var text = ""
        var length = 0
        var segments: [LyricSegment] = []

        init(interval: Interval, role: LyricRole, agent: String?, key: String?, language: String?) {
            self.interval = interval
            self.role = role
            self.agent = agent
            self.key = key
            self.language = language
        }

        func append(_ value: String, span: Interval?) {
            let end = length + value.utf16.count
            if let startTime = span?.start, let endTime = span?.end, startTime < endTime, length < end {
                if let previous = segments.last, previous.utf16Range.upperBound == length,
                   previous.startTime == startTime, previous.endTime == endTime {
                    segments.removeLast()
                    segments.append(LyricSegment(text: previous.text + value,
                                                 utf16Range: previous.utf16Range.lowerBound..<end,
                                                 startTime: startTime, endTime: endTime))
                } else {
                    segments.append(LyricSegment(text: value, utf16Range: length..<end,
                                                 startTime: startTime, endTime: endTime))
                }
            }
            length = end
            text += value
        }

        func model(linkedTo primary: Line?) -> LyricLine {
            LyricLine(startTime: interval.start ?? segments.map(\.startTime).min() ?? primary?.interval.start,
                      endTime: interval.end ?? primary?.interval.end,
                      text: text, segments: segments, role: role, agent: agent ?? primary?.agent,
                      key: key, language: language)
        }
    }

    struct Frame {
        let name: String
        let interval: Interval
        let line: Line?
        let timedSpan: Interval?
        let agent: String?
        let language: String?
        let auxiliaryRole: LyricRole?
        var childrenEnd: Double?
        let sequential: Bool
    }

    let timing: TTMLParser.TimingMode
    var valid = false
    var frames: [Frame] = []
    var lines: [Line] = []
    var warnings: [String] = []
    var declaredPrecision: TimingPrecision?
    var frameRate = 30.0
    var tickRate = 1.0
    var subFrameRate = 1.0

    init(timing: TTMLParser.TimingMode) {
        self.timing = timing
    }

    var result: ParsedLyrics {
        var primaryByKey: [String: Line] = [:]
        for line in lines where line.role == .primary {
            if let key = line.key, primaryByKey[key] == nil { primaryByKey[key] = line }
        }
        let models = lines.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .map { line in line.model(linkedTo: line.key.flatMap { primaryByKey[$0] }) }
        let primary = models.filter { $0.role == .primary }
        let precision: TimingPrecision
        if primary.contains(where: { !$0.segments.isEmpty }) {
            precision = declaredPrecision ?? .segment
        } else {
            precision = primary.contains { $0.startTime != nil } ? .line : .unsynchronized
        }
        return ParsedLyrics(timingPrecision: precision, lines: models, warnings: warnings)
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String]) {
        guard frames.count < 128 else {
            parser.abortParsing()
            return
        }
        let parent = frames.last
        if parent == nil {
            valid = name == "tt"
            frameRate = positive(attribute("frameRate", in: attributes)) ?? frameRate
            if let multiplier = attribute("frameRateMultiplier", in: attributes)?.split(separator: " "),
               multiplier.count == 2, let a = positive(String(multiplier[0])),
               let b = positive(String(multiplier[1])) {
                frameRate *= a / b
            }
            tickRate = positive(attribute("tickRate", in: attributes)) ?? tickRate
            subFrameRate = positive(attribute("subFrameRate", in: attributes)) ?? subFrameRate
        }

        if let declared = attribute("timing", in: attributes)?.lowercased() {
            if declared == "word" { declaredPrecision = .word }
            if declared == "syllable" { declaredPrecision = .syllable }
        }
        let agent = attribute("agent", in: attributes) ?? parent?.agent
        let language = attribute("lang", in: attributes) ?? parent?.language
        let interval = resolve(attributes, parent: parent, line: parser.lineNumber)
        var line = parent?.line
        var span = parent?.timedSpan
        let role = specialRole(attribute("role", in: attributes))
        let inBody = frames.contains { $0.name == "body" }
        var auxiliaryRole = parent?.auxiliaryRole
        if frames.contains(where: { $0.name == "iTunesMetadata" }) {
            if name == "translation", attributes["type"] != "replacement" { auxiliaryRole = .translation }
            if name == "transliteration" { auxiliaryRole = .romanization }
        }
        if inBody, name == "p" || (name == "span" && line != nil && role != nil) {
            let key = attribute("key", in: attributes) ?? (name == "span" ? line?.key : nil)
            let created = Line(interval: interval, role: role ?? .primary, agent: agent, key: key, language: language)
            line = created
            span = nil
            lines.append(created)
        } else if name == "text", let auxiliaryRole, let key = attributes["for"] {
            let created = Line(interval: interval, role: auxiliaryRole, agent: agent, key: key, language: language)
            line = created
            span = nil
            lines.append(created)
        } else if name == "span", line != nil, attributes["begin"] != nil {
            if let start = interval.start, let end = interval.end, end > start {
                // An inherited paragraph end alone does not establish a segment's duration.
                if attributes["end"] != nil || attributes["dur"] != nil {
                    span = interval
                } else {
                    warn("Incomplete span timing at XML line \(parser.lineNumber)")
                }
            } else {
                warn("Incomplete or reversed span timing at XML line \(parser.lineNumber)")
            }
        }

        if name == "br" { line?.append("\n", span: span) }
        frames.append(Frame(name: name, interval: interval, line: line, timedSpan: span,
                            agent: agent, language: language, auxiliaryRole: auxiliaryRole,
                            childrenEnd: nil, sequential: attributes["timeContainer"] == "seq"))
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?,
                qualifiedName: String?) {
        guard let closed = frames.popLast(), let end = closed.interval.end, !frames.isEmpty else { return }
        if frames[frames.count - 1].sequential {
            frames[frames.count - 1].childrenEnd = end
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        frames.last?.line?.append(string, span: frames.last?.timedSpan)
    }

    func parser(_ parser: XMLParser, foundCDATA data: Data) {
        if let string = String(data: data, encoding: .utf8) { self.parser(parser, foundCharacters: string) }
    }

    private func resolve(_ attributes: [String: String], parent: Frame?, line: Int) -> Interval {
        let parentStart = parent?.childrenEnd ?? parent?.interval.start
        func read(_ key: String) -> (Double, Bool)? {
            guard let value = attributes[key] else { return nil }
            if let time = parseTime(value) { return time }
            warn("Invalid \(key) at XML line \(line)")
            return nil
        }
        func coordinate(_ time: (seconds: Double, offset: Bool)) -> Double {
            let relative = timing == .parentRelative || time.offset
            return time.seconds + (relative ? parentStart ?? 0 : 0)
        }

        let start = read("begin").map(coordinate) ?? parentStart
        let durationEnd = read("dur").map { (start ?? 0) + $0.0 }
        let explicitEnd = read("end").map(coordinate)
        let end = [durationEnd, explicitEnd, parent?.interval.end].compactMap { $0 }.min()
        if let start, let end, start >= end {
            warn("Empty or reversed interval at XML line \(line)")
        }
        return Interval(start: start, end: end)
    }

    private func parseTime(_ raw: String) -> (Double, Bool)? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for (suffix, scale) in [("ms", 0.001), ("h", 3600.0), ("m", 60.0), ("s", 1.0),
                                ("f", 1 / frameRate), ("t", 1 / tickRate)] where value.hasSuffix(suffix) {
            guard let number = nonnegative(String(value.dropLast(suffix.count))),
                  (number * scale).isFinite else { return nil }
            return (number * scale, true)
        }

        let fields = value.split(separator: ":", omittingEmptySubsequences: false)
        if fields.count == 4 {
            let frameParts = fields[3].split(separator: ".", omittingEmptySubsequences: false)
            guard let hour = nonnegative(String(fields[0])), let min = nonnegative(String(fields[1])),
                  let second = nonnegative(String(fields[2])), let frameField = frameParts.first,
                  let frame = nonnegative(String(frameField)), frameParts.count <= 2,
                  min < 60, second < 60, frame < ceil(frameRate) else { return nil }
            let subframe = frameParts.count == 2 ? nonnegative(String(frameParts[1])) : 0
            guard let subframe, subframe < subFrameRate else { return nil }
            let total = hour * 3600 + min * 60 + second + (frame + subframe / subFrameRate) / frameRate
            return total.isFinite ? (total, false) : nil
        }

        guard (1...3).contains(fields.count) else { return nil }
        var total = 0.0
        for (index, field) in fields.enumerated() {
            guard let component = nonnegative(String(field)), index == 0 || component < 60 else { return nil }
            total = total * 60 + component
        }
        return total.isFinite ? (total, false) : nil
    }

    private func attribute(_ name: String, in attributes: [String: String]) -> String? {
        attributes[name] ?? attributes.keys.sorted().first { $0.hasSuffix(":" + name) }.flatMap { attributes[$0] }
    }

    private func specialRole(_ raw: String?) -> LyricRole? {
        let names = (raw ?? "").lowercased().split(whereSeparator: \.isWhitespace).compactMap { token in
            token.split(separator: ":").last.map { $0.hasPrefix("x-") ? $0.dropFirst(2) : $0 }
        }
        if names.contains("bg") || names.contains("background") { return .background }
        if names.contains("translation") { return .translation }
        if names.contains("transliteration") || names.contains("romanization") || names.contains("roman") { return .romanization }
        return nil
    }

    private func nonnegative(_ value: String) -> Double? {
        guard let number = Double(value), number.isFinite, number >= 0 else { return nil }
        return number
    }

    private func positive(_ value: String?) -> Double? {
        guard let value, let number = nonnegative(value), number > 0 else { return nil }
        return number
    }

    private func warn(_ message: String) {
        if warnings.count < 40 { warnings.append(message) }
    }
}
