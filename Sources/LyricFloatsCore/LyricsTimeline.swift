import Foundation

public struct LyricsTimeline: Sendable {
    public struct Preview: Sendable {
        public let current: LyricLine?
        public let next: LyricLine?
        public let outgoing: LyricLine?
        public let transitionStart: TimeInterval?
        public let interlude: Range<TimeInterval>?
    }

    public struct Frame: Sendable {
        public let active: [LyricLine]
        public let next: LyricLine?
        public let preview: Preview
        public var current: LyricLine? { active.last }

        public func segment(at time: TimeInterval) -> LyricSegment? {
            current?.segments.last { $0.startTime <= time && time < $0.endTime }
        }
    }

    private struct Entry: Sendable {
        let line: LyricLine
        let start: TimeInterval
        let end: TimeInterval
        let maxEndThroughEntry: TimeInterval
        let previewEnd: TimeInterval
        let latestPreviewEndingIndex: Int
    }

    private let entries: [Entry]
    public let firstUntimed: LyricLine?
    public var hasTimedLyrics: Bool { !entries.isEmpty }

    public init(lines: [LyricLine], trackDuration: TimeInterval = 0) {
        let primary = lines.filter { $0.role == .primary }
        firstUntimed = primary.first { $0.startTime == nil }
        let ordered = primary.enumerated().compactMap { index, line in
            line.startTime.map { (index: index, line: line, start: $0) }
        }.sorted { ($0.start, $0.index) < ($1.start, $1.index) }

        var nextDistinct = trackDuration > 0 ? trackDuration : .infinity
        var ends = Array(repeating: nextDistinct, count: ordered.count)
        for index in ordered.indices.reversed() {
            if index + 1 < ordered.count, ordered[index].start < ordered[index + 1].start {
                nextDistinct = ordered[index + 1].start
            }
            ends[index] = nextDistinct
        }

        var prefixEnd = -Double.infinity
        var latestPreviewEnd = -Double.infinity
        var latestPreviewEndingIndex = 0
        entries = ordered.enumerated().map { index, item in
            let end = max(item.start, item.line.endTime ?? ends[index])
            prefixEnd = max(prefixEnd, end)
            let previewEnd = max(item.start, min(end, item.line.segments.map(\.endTime).max() ?? end))
            if previewEnd >= latestPreviewEnd {
                latestPreviewEnd = previewEnd
                latestPreviewEndingIndex = index
            }
            return Entry(line: item.line, start: item.start, end: end, maxEndThroughEntry: prefixEnd,
                         previewEnd: previewEnd, latestPreviewEndingIndex: latestPreviewEndingIndex)
        }
    }

    public func frame(at position: TimeInterval, offset: TimeInterval = 0) -> Frame {
        let time = position + offset
        var low = 0
        var high = entries.count
        while low < high {
            let mid = low + (high - low) / 2
            if entries[mid].start <= time {
                low = mid + 1
            } else {
                high = mid
            }
        }

        var active: [LyricLine] = []
        var currentIndex: Int?
        var cursor = low
        while cursor > 0, entries[cursor - 1].maxEndThroughEntry > time {
            cursor -= 1
            if entries[cursor].end > time {
                if currentIndex == nil { currentIndex = cursor }
                active.append(entries[cursor].line)
            }
        }

        let next = low < entries.count ? entries[low].line : nil
        return Frame(active: active.reversed(), next: next,
                     preview: preview(currentIndex: currentIndex, nextIndex: low, at: time))
    }

    public func previewWhenStopped(at position: TimeInterval) -> Preview? {
        let preview = frame(at: position).preview
        if preview.current != nil || preview.next != nil || preview.interlude != nil {
            return preview
        }
        // The live preview fades out the final line. Keep it readable when playback stops.
        guard let previous = preview.outgoing else { return nil }
        return Preview(current: previous, next: nil, outgoing: nil, transitionStart: nil, interlude: nil)
    }

    private func preview(currentIndex: Int?, nextIndex: Int, at time: TimeInterval) -> Preview {
        func lastWithSameStart(as index: Int) -> Int {
            var last = index
            while last + 1 < entries.count, entries[last + 1].start == entries[last].start {
                last += 1
            }
            return last
        }

        var focus = currentIndex.flatMap { entries[$0].previewEnd > time ? $0 : nil }
        var followingIndex = lastWithSameStart(as: nextIndex)
        if focus == nil, followingIndex < entries.count {
            let preceding = nextIndex > 0 ? entries[entries[nextIndex - 1].latestPreviewEndingIndex] : nil
            let upcoming = entries[followingIndex]
            if let interlude = interlude(before: upcoming, after: preceding), interlude.contains(time) {
                return Preview(current: nil, next: upcoming.line, outgoing: preceding?.line,
                               transitionStart: interlude.lowerBound, interlude: interlude)
            }
            if nextIndex > 0 {
                focus = followingIndex
                followingIndex = lastWithSameStart(as: followingIndex + 1)
            }
        }

        let following = followingIndex < entries.count ? entries[followingIndex].line : nil
        guard let focus else {
            let previous = nextIndex > 0 ? entries[entries[nextIndex - 1].latestPreviewEndingIndex] : nil
            return Preview(current: entries.isEmpty ? firstUntimed : nil, next: following,
                           outgoing: previous?.line, transitionStart: previous?.previewEnd, interlude: nil)
        }

        let current = entries[focus]
        var firstAtStart = focus
        while firstAtStart > 0, entries[firstAtStart - 1].start == current.start {
            firstAtStart -= 1
        }
        if firstAtStart == 0 {
            return Preview(current: current.line, next: following, outgoing: nil,
                           transitionStart: current.start, interlude: nil)
        }

        let chronologicalPrevious = entries[firstAtStart - 1]
        let lastEnding = entries[chronologicalPrevious.latestPreviewEndingIndex]
        if interlude(before: current, after: lastEnding) != nil {
            return Preview(current: current.line, next: following, outgoing: nil,
                           transitionStart: current.start, interlude: nil)
        }
        let outgoing = lastEnding.previewEnd <= current.start ? lastEnding : chronologicalPrevious
        return Preview(current: current.line, next: following, outgoing: outgoing.line,
                       transitionStart: min(current.start, lastEnding.previewEnd), interlude: nil)
    }

    private func interlude(before upcoming: Entry, after preceding: Entry?) -> Range<TimeInterval>? {
        let start = preceding?.previewEnd ?? 0
        let end = upcoming.start
        let minimum = preceding == nil ? 5.0 : 7.0
        guard start.isFinite, end.isFinite, end - start >= minimum else { return nil }
        return start..<end
    }
}
