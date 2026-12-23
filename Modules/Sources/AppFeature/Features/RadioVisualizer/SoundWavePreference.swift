import Extensions
import Foundation

enum SoundWavePreference {
    /// Older Radio settings stored a JSON blob. All hosts now observe a native AppStorage Bool.
    static func read(in defaults: UserDefaults = .standard) -> Bool {
        let key = UserDefaults.Key.soundWaveEffectDisplay
        if let value = defaults.object(forKey: key) as? Bool { return value }
        guard let data = defaults.data(forKey: key),
              let value = try? JSONDecoder().decode(Bool.self, from: data) else { return true }
        defaults.set(value, forKey: key)
        return value
    }
}
