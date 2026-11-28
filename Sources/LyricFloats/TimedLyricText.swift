import LyricFloatsCore
import SwiftUI

@available(macOS 15.0, *)
struct TimedLyricText: View {
    let line: LyricLine
    let position: Double
    let estimatedProgress: Double?
    let baseColor: Color
    let highlightColor: Color
    let unsungOpacity: Double
    let sungOpacity: Double

    private struct LayoutKey: Equatable {
        let line: LyricLine
        let wholeLine: Bool
    }

    @State private var cached: (key: LayoutKey, text: Text)?

    init(line: LyricLine, position: Double, estimatedProgress: Double?,
         baseColor: Color, highlightColor: Color, unsungOpacity: Double, sungOpacity: Double) {
        self.line = line
        self.position = position
        self.estimatedProgress = estimatedProgress
        self.baseColor = baseColor
        self.highlightColor = highlightColor
        self.unsungOpacity = unsungOpacity
        self.sungOpacity = sungOpacity
    }

    var body: some View {
        let key = LayoutKey(line: line, wholeLine: estimatedProgress != nil)
        let text = cached.flatMap { $0.key == key ? $0.text : nil } ?? markedText(for: key)
        text.textRenderer(SegmentSweepRenderer(segments: line.segments, position: position,
                                               estimatedProgress: estimatedProgress,
                                               baseColor: baseColor, highlightColor: highlightColor,
                                               unsungOpacity: unsungOpacity, sungOpacity: sungOpacity))
            .onChange(of: key, initial: true) { _, newKey in
                cached = (newKey, text)
            }
    }

    private func markedText(for key: LayoutKey) -> Text {
        if key.wholeLine {
            return Text(verbatim: key.line.text).customAttribute(SegmentIndex(index: 0)).foregroundColor(.white)
        }
        var result = Text(verbatim: "")
        forEachLyricChunk(in: key.line) { chunk, owner in
            let text = Text(verbatim: chunk)
            if let owner {
                result = result + text.customAttribute(SegmentIndex(index: owner))
            } else {
                result = result + text
            }
        }
        return result.foregroundColor(.white)
    }
}

func forEachLyricChunk(in line: LyricLine, _ consume: (String, Int?) -> Void) {
    var chunk = ""
    var owner: Int?
    var offset = 0
    var candidate = 0

    for character in line.text {
        let next = offset + String(character).utf16.count
        while candidate < line.segments.count, line.segments[candidate].utf16Range.upperBound <= offset {
            candidate += 1
        }
        var segment: Int?
        if candidate < line.segments.count,
           line.segments[candidate].utf16Range.lowerBound <= offset,
           line.segments[candidate].utf16Range.upperBound >= next {
            segment = candidate
        }
        if segment != owner {
            if !chunk.isEmpty { consume(chunk, owner) }
            chunk = ""
            owner = segment
        }
        chunk.append(character)
        offset = next
    }
    if !chunk.isEmpty { consume(chunk, owner) }
}

@available(macOS 15.0, *)
private struct SegmentIndex: TextAttribute {
    let index: Int
}

@available(macOS 15.0, *)
private struct SegmentSweepRenderer: TextRenderer {
    let segments: [LyricSegment]
    let position: Double
    let estimatedProgress: Double?
    let baseColor: Color
    let highlightColor: Color
    let unsungOpacity: Double
    let sungOpacity: Double

    private struct Fragment {
        let run: Text.Layout.Run
        let lineIndex: Int
        let bounds: CGRect

        var rightToLeft: Bool { run.layoutDirection == .rightToLeft }

        func clipPath(sweptWidth: CGFloat, isSung: Bool) -> Path {
            let boundary = rightToLeft ? bounds.maxX - sweptWidth : bounds.minX + sweptWidth
            let leftSide = isSung != rightToLeft
            let left = leftSide ? bounds.minX - 4 : boundary
            let right = leftSide ? boundary : bounds.maxX + 4
            return Path(CGRect(x: left, y: bounds.minY - 4, width: right - left, height: bounds.height + 8))
        }
    }

    private struct Fill {
        let fragment: Fragment
        let width: CGFloat
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        var dimRuns: [(run: Text.Layout.Run, clip: Path?)] = []
        var fragments: [Int: [Fragment]] = [:]
        var inkBounds = CGRect.null
        for (lineIndex, line) in layout.enumerated() {
            inkBounds = inkBounds.union(line.typographicBounds.rect)
            for run in line {
                let rect = run.typographicBounds.rect
                guard let marker = run[SegmentIndex.self], rect.width > 0, rect.height > 0 else {
                    if unsungOpacity > 0 { dimRuns.append((run, nil)) }
                    continue
                }
                fragments[marker.index, default: []].append(Fragment(run: run, lineIndex: lineIndex, bounds: rect))
            }
        }

        var fills: [Fill] = []
        for (index, pieces) in fragments {
            let progress = estimatedProgress ?? segments[index].progress(at: position)
            guard let first = pieces.first else { continue }
            if progress <= 0 {
                if unsungOpacity > 0 {
                    for piece in pieces { dimRuns.append((piece.run, nil)) }
                }
                continue
            }
            let ordered = pieces.sorted { left, right in
                if left.lineIndex != right.lineIndex { return left.lineIndex < right.lineIndex }
                if first.rightToLeft { return left.bounds.maxX > right.bounds.maxX }
                return left.bounds.minX < right.bounds.minX
            }
            let widths = KaraokeSweep.revealedWidths(ordered.map { $0.bounds.width }, progress: progress)
            for (fragment, width) in zip(ordered, widths) {
                if unsungOpacity > 0, width < fragment.bounds.width {
                    let clip = width > 0 ? fragment.clipPath(sweptWidth: width, isSung: false) : nil
                    dimRuns.append((fragment.run, clip))
                }
                if sungOpacity > 0, width > 0 {
                    fills.append(Fill(fragment: fragment, width: width))
                }
            }
        }
        if !dimRuns.isEmpty {
            var base = context
            base.addFilter(.colorMultiply(baseColor))
            base.opacity *= unsungOpacity
            base.drawLayer { layer in
                for (run, clip) in dimRuns {
                    var part = layer
                    if let clip { part.clip(to: clip) }
                    part.draw(run)
                }
            }
        }
        guard !fills.isEmpty else { return }

        // The two colors occupy disjoint regions of the same shaped glyphs.
        var accent = context
        accent.clipToLayer { mask in
            for fill in fills {
                let fragment = fill.fragment
                var clipped = mask
                if fill.width < fragment.bounds.width {
                    clipped.clip(to: fragment.clipPath(sweptWidth: fill.width, isSung: true))
                }
                clipped.draw(fragment.run)
            }
        }
        accent.opacity *= sungOpacity
        accent.fill(Path(inkBounds.insetBy(dx: -8, dy: -8)), with: .color(highlightColor))
    }
}
