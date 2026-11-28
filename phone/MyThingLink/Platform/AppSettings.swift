import Foundation
import MyThingLinkKit

/// Phone-side settings, kept in UserDefaults: what the device gets (`config`) and which
/// calendars to send (phone only).
@MainActor @Observable
final class AppSettings {
    private(set) var config: DeviceConfig
    /// Calendars to send. nil until the user first changes the selection, meaning all.
    private(set) var selectedCalendarIDs: Set<String>?
    /// Called once changes settle (debounced, so a dragged slider sends one Config).
    @ObservationIgnored var onChange: (@MainActor () -> Void)?

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var pendingChange: Task<Void, Never>?
    private static let configKey = "deviceConfig"
    private static let calendarsKey = "selectedCalendarIDs"
    private static let settle: Duration = .milliseconds(600)

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        config = DeviceConfig.load(from: defaults.data(forKey: Self.configKey))
        selectedCalendarIDs = (defaults.array(forKey: Self.calendarsKey) as? [String]).map(Set.init)
    }

    // MARK: device config

    func update(_ edit: (inout DeviceConfig) -> Void) {
        var new = config
        edit(&new)
        new = new.clamped()
        guard new != config else { return }
        config = new
        defaults.set(new.stored(), forKey: Self.configKey)
        changed()
    }

    func resetConfig() {
        update { $0 = .defaults }
    }

    // MARK: calendars

    func isSelected(_ id: String) -> Bool {
        selectedCalendarIDs?.contains(id) ?? true
    }

    /// `all` is the full list, used the first time the selection is narrowed.
    func setSelected(_ id: String, _ on: Bool, all: [String]) {
        var ids = selectedCalendarIDs ?? Set(all)
        if on { ids.insert(id) } else { ids.remove(id) }
        selectedCalendarIDs = ids
        defaults.set(Array(ids).sorted(), forKey: Self.calendarsKey)
        changed()
    }

    // MARK: private

    /// Saved immediately; the device is told once edits stop for a moment.
    private func changed() {
        pendingChange?.cancel()
        pendingChange = Task { [weak self] in
            try? await Task.sleep(for: Self.settle)
            guard !Task.isCancelled else { return }
            self?.onChange?()
        }
    }
}
