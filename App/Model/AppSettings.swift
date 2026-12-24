import AppKit
import Combine
import GrosCore

/// User preferences, persisted in UserDefaults. The slider and format selector write here,
/// so the menu bar and the Finder Quick Actions always use the last values.
@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    @Published var conversion: ConversionSettings { didSet { save() } }
    /// Format selected when the app starts.
    @Published var defaultTarget: OutputTarget { didSet { save() } }
    @Published var hideDockIcon: Bool {
        didSet {
            save()
            applyActivationPolicy()
        }
    }

    private let defaults: UserDefaults
    private enum Key {
        static let conversion = "conversionSettings"
        static let defaultTarget = "defaultTarget"
        static let hideDockIcon = "hideDockIcon"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let decoder = JSONDecoder()
        var conversion = defaults.data(forKey: Key.conversion)
            .flatMap { try? decoder.decode(ConversionSettings.self, from: $0) } ?? ConversionSettings()
        let defaultTarget = defaults.data(forKey: Key.defaultTarget)
            .flatMap { try? decoder.decode(OutputTarget.self, from: $0) } ?? .keepFormat
        conversion.target = defaultTarget
        // The window always starts on "Sobrescribir"; the menu bar and Quick Actions ignore it.
        conversion.overwritesOriginal = true
        conversion.outputFolder = nil
        self.conversion = conversion
        self.defaultTarget = defaultTarget
        hideDockIcon = defaults.bool(forKey: Key.hideDockIcon)
    }

    var target: OutputTarget {
        get { conversion.target }
        set { conversion.target = newValue }
    }

    var sliderQuality: Int {
        get { conversion.sliderQuality }
        set { conversion.sliderQuality = newValue }
    }

    func resetQualities() {
        conversion.qualities = ConversionSettings.recommendedQualities
        conversion.keepFormatQuality = ConversionSettings().keepFormatQuality
    }

    func applyActivationPolicy() {
        let policy: NSApplication.ActivationPolicy = hideDockIcon ? .accessory : .regular
        guard NSApp.activationPolicy() != policy else { return }
        NSApp.setActivationPolicy(policy)
        if policy == .regular { NSApp.activate(ignoringOtherApps: true) }
    }

    private func save() {
        let encoder = JSONEncoder()
        defaults.set(try? encoder.encode(conversion), forKey: Key.conversion)
        defaults.set(try? encoder.encode(defaultTarget), forKey: Key.defaultTarget)
        defaults.set(hideDockIcon, forKey: Key.hideDockIcon)
    }
}
