import LyricFloatsCore
import SwiftUI

@MainActor
struct LivePreview: View {
    @ObservedObject var model: ProbeModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var style: FloatingLyricsStyle { model.floatingStyle }
    private var previewScale: Double { style.showsNextLine ? style.nextFontSize / style.mainFontSize : 1 }
    private var previewBlur: Double { style.showsNextLine && style.blurNextLine ? 1.2 : 0 }
    private var highlightColor: Color { style.highlightColor?.color ?? .accentColor }
    private let transitionDuration = 0.34

    var body: some View {
        GeometryReader { geometry in
            TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !isAnimating)) { _ in
                let time = model.clock.anchor?.estimated(at: .now) ?? 0
                let frame = model.timeline?.frame(at: time).preview
                let progress = transitionProgress(start: frame?.transitionStart, current: frame?.current,
                                                  next: frame?.next, time: time)
                let step = style.showsNextLine ? style.nextLineDistance : 0
                ZStack {
                    if style.showsNextLine, let next = frame?.next {
                        lyricText(next.text, color: style.mainColor.color)
                            .font(.system(size: style.nextFontSize, weight: .semibold))
                            .blur(radius: previewBlur)
                            .opacity(style.unsungOpacity * (frame?.current == nil ? 1 : progress))
                            .offset(y: frame?.interlude == nil ? step * (1 + (1 - progress) * 0.5) : step)
                    }
                    if progress < 1, let previous = frame?.outgoing {
                        currentText(previous, at: frame?.transitionStart ?? time,
                                    fallbackEnd: frame?.transitionStart, baseColor: style.mainColor.color)
                            .scaleEffect(1 - 0.28 * progress)
                            .blur(radius: 5 * progress)
                            .opacity(1 - progress)
                            .offset(y: -min(53, geometry.size.height * 0.32) * progress)
                            .accessibilityHidden(true)
                    }
                    if let interlude = frame?.interlude {
                        interludeDots(at: time, during: interlude)
                            .opacity(progress)
                    } else if let current = frame?.current {
                        currentText(current, at: time, fallbackEnd: frame?.next?.startTime ?? model.track?.duration,
                                    baseColor: style.mainColor.color)
                            .scaleEffect(previewScale + (1 - previewScale) * progress)
                            .blur(radius: previewBlur * (1 - progress))
                            .offset(y: step * (1 - progress))
                    }
                }
                .font(.system(size: style.mainFontSize, weight: .semibold))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .shadow(color: .black.opacity(0.9), radius: 3, x: 0, y: 2)
                .padding(.horizontal, 14)
                .frame(width: geometry.size.width, height: geometry.size.height)
                .offset(y: -10)
                .allowsHitTesting(false)
            }
        }
        .background { floatingBackground }
    }

    @ViewBuilder
    private var floatingBackground: some View {
        if style.glassBackground {
            let shape = RoundedRectangle(cornerRadius: 18)
            #if compiler(>=6.2)
            if #available(macOS 26.0, *) {
                Color.clear.glassEffect(.regular, in: shape)
            } else {
                shape.fill(.regularMaterial)
            }
            #else
            shape.fill(.regularMaterial)
            #endif
        }
    }

    private var isAnimating: Bool {
        model.previewVisible && model.state == .playing && model.timeline?.hasTimedLyrics == true
    }

    private func transitionProgress(start: Double?, current: LyricLine?, next: LyricLine?, time: Double) -> Double {
        guard !reduceMotion, let start else { return 1 }
        let end = [current?.endTime, next?.startTime].compactMap { $0 }.min()
        let duration = end.map { min(transitionDuration, max(0.02, ($0 - start) * 0.9)) } ?? transitionDuration
        let linear = min(1, max(0, (time - start) / duration))
        return linear * linear * (3 - 2 * linear)
    }

    private func lyricText(_ text: String, color: Color) -> some View {
        Text(verbatim: text).foregroundStyle(color)
    }

    @ViewBuilder
    private func currentText(_ line: LyricLine, at time: Double, fallbackEnd: Double?, baseColor: Color) -> some View {
        let estimated = estimatedProgress(for: line, at: time, fallbackEnd: fallbackEnd)
        if #available(macOS 15, *), !line.segments.isEmpty || estimated != nil {
            TimedLyricText(line: line, position: time, estimatedProgress: estimated,
                           baseColor: baseColor, highlightColor: highlightColor,
                           unsungOpacity: style.unsungOpacity, sungOpacity: style.sungOpacity)
        } else if !line.segments.isEmpty {
            Text(legacyHighlight(line, at: time, baseColor: baseColor))
        } else {
            let active = line.startTime.map { time >= $0 } ?? false
            lyricText(line.text, color: active ? highlightColor.opacity(style.sungOpacity)
                                               : baseColor.opacity(style.unsungOpacity))
        }
    }

    private func interludeDots(at time: Double, during interval: Range<Double>) -> some View {
        let progress = KaraokeSweep.lineProgress(at: time, start: interval.lowerBound, end: interval.upperBound) ?? 0
        let diameter = max(6, style.mainFontSize * 0.42)
        return HStack(spacing: diameter * 0.65) {
            ForEach(0..<3) { index in
                let fraction = min(1, max(0, progress * 3 - Double(index)))
                Circle()
                    .fill(style.mainColor.color.opacity(style.unsungOpacity))
                    .mask(alignment: .trailing) {
                        Rectangle().frame(width: diameter * (1 - fraction))
                    }
                    .overlay {
                        Circle()
                            .fill(highlightColor.opacity(style.sungOpacity))
                            .mask(alignment: .leading) {
                                Rectangle().frame(width: diameter * fraction)
                            }
                    }
                    .frame(width: diameter, height: diameter)
            }
        }
        .accessibilityLabel(model.interfaceLanguage.text("Instrumental break"))
    }

    private func estimatedProgress(for line: LyricLine, at time: Double, fallbackEnd: Double?) -> Double? {
        guard line.segments.isEmpty, let start = line.startTime, let end = line.endTime ?? fallbackEnd else {
            return nil
        }
        return KaraokeSweep.lineProgress(at: time, start: start, end: end)
    }

    private func legacyHighlight(_ line: LyricLine, at time: Double, baseColor: Color) -> AttributedString {
        var attributed = AttributedString()
        forEachLyricChunk(in: line) { chunk, owner in
            let progress = owner.map { line.segments[$0].progress(at: time) } ?? 0
            var part = AttributedString(chunk)
            part.foregroundColor = progress > 0
                ? highlightColor.opacity(style.sungOpacity * (0.45 + 0.55 * progress))
                : baseColor.opacity(style.unsungOpacity)
            attributed += part
        }
        return attributed
    }
}
