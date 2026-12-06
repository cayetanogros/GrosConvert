import Foundation

/// Everything the engine needs to know about what the user wants. Shared by the window,
/// the menu bar and the Finder Quick Actions.
public struct ConversionSettings: Codable, Sendable, Equatable {
    public var target: OutputTarget
    /// Quality 0-100 per output format, so switching format keeps each one's last value.
    public var qualities: [ImageFormat: Int]
    /// Quality used for every file when only compressing (keeping each file's format).
    public var keepFormatQuality: Int
    /// Appended to the original name: foto.jpg -> foto-min.webp.
    public var suffix: String

    public init(target: OutputTarget = .keepFormat,
                qualities: [ImageFormat: Int] = ConversionSettings.recommendedQualities,
                keepFormatQuality: Int = 80,
                suffix: String = ConversionSettings.defaultSuffix) {
        self.target = target
        self.qualities = qualities
        self.keepFormatQuality = keepFormatQuality
        self.suffix = suffix
    }

    public static let defaultSuffix = "-min"

    /// Missing keys fall back to defaults, so settings saved by older versions survive updates.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = ConversionSettings()
        target = try container.decodeIfPresent(OutputTarget.self, forKey: .target) ?? defaults.target
        qualities = defaults.qualities.merging(
            try container.decodeIfPresent([ImageFormat: Int].self, forKey: .qualities) ?? [:]) { $1 }
        keepFormatQuality = try container.decodeIfPresent(Int.self, forKey: .keepFormatQuality) ?? defaults.keepFormatQuality
        suffix = try container.decodeIfPresent(String.self, forKey: .suffix) ?? defaults.suffix
    }

    public static var recommendedQualities: [ImageFormat: Int] {
        Dictionary(uniqueKeysWithValues: ImageFormat.allCases.map { ($0, $0.recommendedQuality) })
    }

    public func quality(for format: ImageFormat) -> Int {
        let value = target == .keepFormat ? keepFormatQuality : qualities[format] ?? format.recommendedQuality
        return min(100, max(0, value))
    }

    /// The value the single quality slider shows and edits for the current target.
    public var sliderQuality: Int {
        get {
            switch target {
            case .keepFormat: keepFormatQuality
            case .format(let format): quality(for: format)
            }
        }
        set {
            let value = min(100, max(0, newValue))
            switch target {
            case .keepFormat: keepFormatQuality = value
            case .format(let format): qualities[format] = value
            }
        }
    }

    public func with(target: OutputTarget) -> ConversionSettings {
        var copy = self
        copy.target = target
        return copy
    }
}
