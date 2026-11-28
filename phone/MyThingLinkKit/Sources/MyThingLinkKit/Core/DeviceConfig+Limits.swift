import Foundation

extension DeviceConfig {
    /// Same limits as the device's Pomodoro (`MIN_LEN` / `MAX_LEN`).
    public static let minutesRange = 1...99
    public static let lockGraceRange = 30...300
    /// Not 0: a dark screen looks broken.
    public static let brightnessRange = 5...100
    public static let presetCount = defaults.presets.count

    /// Within limits, with exactly `presetCount` presets (missing ones from the defaults).
    public func clamped() -> DeviceConfig {
        func clamp(_ v: Int, _ r: ClosedRange<Int>) -> Int { min(max(v, r.lowerBound), r.upperBound) }
        let presets = (0..<Self.presetCount).map { i in
            let p = i < presets.count ? presets[i] : Self.defaults.presets[i]
            return PomodoroPreset(focusMin: clamp(p.focusMin, Self.minutesRange), breakMin: clamp(p.breakMin, Self.minutesRange))
        }
        return DeviceConfig(presets: presets,
                            lockGraceS: clamp(lockGraceS, Self.lockGraceRange),
                            brightness: clamp(brightness, Self.brightnessRange),
                            clock24h: clock24h)
    }

    /// Stored JSON → config; defaults if missing or unreadable.
    public static func load(from data: Data?) -> DeviceConfig {
        guard let data, let config = try? JSONDecoder().decode(DeviceConfig.self, from: data) else { return defaults }
        return config.clamped()
    }

    public func stored() -> Data {
        (try? Codec.makeEncoder().encode(self)) ?? Data()
    }
}
