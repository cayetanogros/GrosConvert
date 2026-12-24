import Foundation
import Testing
@testable import GrosCore

@Suite("Settings")
struct SettingsTests {
    @Test("The slider edits the quality of the current target")
    func slider() {
        var settings = ConversionSettings(target: .format(.webp))
        settings.sliderQuality = 55
        #expect(settings.qualities[.webp] == 55)
        #expect(settings.quality(for: .webp) == 55)
        settings.target = .keepFormat
        settings.sliderQuality = 30
        #expect(settings.keepFormatQuality == 30)
        #expect(settings.quality(for: .png) == 30, "keep format uses one quality for every file")
        #expect(settings.qualities[.webp] == 55)
        settings.sliderQuality = 140
        #expect(settings.sliderQuality == 100)
    }

    @Test("Settings saved by an older version decode with defaults")
    func tolerantDecoding() throws {
        let old = Data(#"{"suffix":"_web","target":{"keepFormat":{}}}"#.utf8)
        let settings = try JSONDecoder().decode(ConversionSettings.self, from: old)
        #expect(settings.suffix == "_web")
        #expect(settings.target == .keepFormat)
        #expect(settings.keepFormatQuality == 80)
        #expect(!settings.overwritesOriginal && settings.outputFolder == nil)
        #expect(settings.quality(for: .avif) == 80) // keep format
        #expect(settings.qualities[.avif] == ImageFormat.avif.recommendedQuality)
    }

    @Test("Round trip")
    func roundTrip() throws {
        var settings = ConversionSettings(target: .format(.heic))
        settings.sliderQuality = 42
        settings.outputFolder = URL(fileURLWithPath: "/tmp/salida", isDirectory: true)
        let decoded = try JSONDecoder().decode(ConversionSettings.self, from: JSONEncoder().encode(settings))
        #expect(decoded == settings)
    }
}
