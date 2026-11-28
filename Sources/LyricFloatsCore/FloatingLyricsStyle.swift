import Foundation

public struct LyricsRGB: Codable, Equatable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }
}

public struct FloatingLyricsStyle: Codable, Equatable, Sendable {
    public var mainFontSize = 25.0
    public var nextFontSize = 16.0
    private var nextLineDistanceOverride: Double?

    public var nextLineDistance: Double {
        get { nextLineDistanceOverride ?? ceil(max(44, (mainFontSize + nextFontSize) * 1.12 + 3)) }
        set { nextLineDistanceOverride = newValue }
    }
    // v0.0.13 stored one main opacity; it remains the default for both new regions on upgrade.
    private var mainOpacity = 1.0
    private var sungOpacityOverride: Double?
    private var unsungOpacityOverride: Double?

    public var sungOpacity: Double {
        get { sungOpacityOverride ?? mainOpacity }
        set { sungOpacityOverride = newValue }
    }

    public var unsungOpacity: Double {
        get { unsungOpacityOverride ?? mainOpacity }
        set { unsungOpacityOverride = newValue }
    }
    public var mainColor = LyricsRGB(red: 0.82, green: 0.82, blue: 0.82)
    public var highlightColor: LyricsRGB?
    private var showsNextLineOverride: Bool?
    public var showsNextLine: Bool {
        get { showsNextLineOverride ?? true }
        set { showsNextLineOverride = newValue }
    }
    public var blurNextLine = true
    public var clickThrough = true
    public var glassBackground = false

    public init() {}

    public var panelHeight: Double {
        guard showsNextLine else { return ceil(max(140, mainFontSize * 2.4 + 40)) }
        let textHeight = (mainFontSize + nextFontSize) * 2.4 + 40
        let nextLineHeight = 2 * (nextLineDistance * 1.5 + nextFontSize * 1.25)
        return ceil(max(140, textHeight, nextLineHeight))
    }
}
