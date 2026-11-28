import Foundation

public enum KaraokeSweep {
    /// Visual progress for line-timed lyrics. It has no knowledge of the words within the line.
    public static func lineProgress(at position: TimeInterval, start: TimeInterval,
                                    end: TimeInterval) -> Double? {
        guard start.isFinite, end.isFinite, end > start, position.isFinite else { return nil }
        return min(1, max(0, (position - start) / (end - start)))
    }

    /// Spend a segment's progress across its measured visual fragments, in display order.
    public static func revealedWidths(_ widths: [CGFloat], progress: Double) -> [CGFloat] {
        var remaining = widths.reduce(0, +) * min(1, max(0, progress))
        return widths.map { width in
            let revealed = min(width, remaining)
            remaining -= revealed
            return revealed
        }
    }
}
