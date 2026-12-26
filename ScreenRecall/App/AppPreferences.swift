import Foundation

struct AppPreferences {
    private let defaults: UserDefaults
    private static let enabledKey = "captureEnabled.v1"
    private static let exclusionsKey = "excludedBundleIDs.v1"
    private static let retentionHoursKey = "retentionHours.v1"
    private static let maximumGiBKey = "maximumGiB.v1"
    private static let intervalSecondsKey = "intervalSeconds.v1"

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    // Only a new install enters onboarding. If macOS restarts us during permission
    // approval, take the user back to the opt-in screen instead of starting capture.
    private static let pendingIntroKey = "pendingPermissionIntro.v1"

    var pendingPermissionIntro: Bool {
        get { defaults.bool(forKey: Self.pendingIntroKey) }
        set { defaults.set(newValue, forKey: Self.pendingIntroKey) }
    }

    func isNewInstall(hasDatabase: Bool) -> Bool {
        !hasDatabase && defaults.object(forKey: Self.enabledKey) == nil &&
            defaults.object(forKey: Self.pendingIntroKey) == nil
    }

    var captureEnabled: Bool {
        get { defaults.bool(forKey: Self.enabledKey) }
        set { defaults.set(newValue, forKey: Self.enabledKey) }
    }

    var excludedBundleIDs: Set<String> {
        get { Set(defaults.stringArray(forKey: Self.exclusionsKey) ?? []) }
        set { defaults.set(newValue.sorted(), forKey: Self.exclusionsKey) }
    }

    var retentionHours: Int {
        get {
            let val = defaults.integer(forKey: Self.retentionHoursKey)
            return RetentionOptions.hours.contains(val) ? val : 24
        }
        set { defaults.set(newValue, forKey: Self.retentionHoursKey) }
    }

    var maximumGiB: Int {
        get {
            let val = defaults.integer(forKey: Self.maximumGiBKey)
            return RetentionOptions.maximumGiB.contains(val) ? val : 2
        }
        set { defaults.set(newValue, forKey: Self.maximumGiBKey) }
    }

    var intervalSeconds: Int {
        get {
            let val = defaults.integer(forKey: Self.intervalSecondsKey)
            return [15, 30, 45, 60, 120, 300].contains(val) ? val : 45
        }
        set { defaults.set(newValue, forKey: Self.intervalSecondsKey) }
    }

    static func parseBundleIDs(_ text: String) -> Set<String>? {
        let values = text.split(whereSeparator: { $0 == "," || $0 == "\n" || $0 == ";" })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard values.allSatisfy({ $0.contains(".") && !$0.contains(" ") }) else { return nil }
        return Set(values)
    }
}
