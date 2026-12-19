import Foundation

public enum BrowserMemoryLimitSettings {
    public static let defaultsKey = "BrowserMemoryLimitFraction"
    public static let defaultFraction = 0.5
    public static let allowedRange = 0.25...0.9

    public static func normalizedFraction(_ value: Double) -> Double {
        guard value.isFinite else { return defaultFraction }
        return min(max(value, allowedRange.lowerBound), allowedRange.upperBound)
    }

    public static func currentFraction(
        userDefaults: UserDefaults = .standard
    ) -> Double {
        guard userDefaults.object(forKey: defaultsKey) != nil else {
            return defaultFraction
        }
        return normalizedFraction(userDefaults.double(forKey: defaultsKey))
    }
}

public enum TabMemorySaverMode: String, CaseIterable, Identifiable, Sendable {
    case balanced
    case aggressive
    case off

    public var id: Self { self }

    /// Maximum number of recently used background tabs kept live before older
    /// idle tabs are eligible for automatic eviction.
    public var hotBackgroundTabCount: Int {
        switch self {
        case .balanced: 4
        case .aggressive: 2
        case .off: .max
        }
    }

    /// Idle interval after which background tabs outside the hot working set
    /// are evicted to reclaim WebKit WebContent RAM.
    public var idleEvictionTimeout: TimeInterval? {
        switch self {
        case .balanced: 600
        case .aggressive: 300
        case .off: nil
        }
    }

    public var protectsPinnedTabsWhenIdle: Bool {
        self == .balanced
    }

    public var evictsOnWarningPressure: Bool {
        self != .off
    }
}

public enum BrowserTabSleepSettings {
    public static let modeDefaultsKey = "BrowserTabMemorySaverMode"
    public static let excludedDomainsDefaultsKey = "BrowserTabSleepExcludedDomains"
    public static let defaultMode: TabMemorySaverMode = .balanced

    public static func currentMode(
        userDefaults: UserDefaults = .standard
    ) -> TabMemorySaverMode {
        guard let raw = userDefaults.string(forKey: modeDefaultsKey),
              let mode = TabMemorySaverMode(rawValue: raw)
        else { return defaultMode }
        return mode
    }

    public static func excludedDomains(
        userDefaults: UserDefaults = .standard
    ) -> Set<String> {
        let raw = userDefaults.string(forKey: excludedDomainsDefaultsKey) ?? ""
        return Set(
            raw
                .split(whereSeparator: { $0 == "," || $0 == "\n" || $0 == " " || $0 == ";" })
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                .filter { !$0.isEmpty }
        )
    }

    public static func isHostExcluded(
        _ host: String?,
        excludedDomains: Set<String>
    ) -> Bool {
        guard let host = host?.lowercased(), !host.isEmpty, !excludedDomains.isEmpty else {
            return false
        }
        return excludedDomains.contains { domain in
            host == domain || host.hasSuffix("." + domain)
        }
    }
}

public enum MemoryPressureLevel: Sendable {
    case normal
    case warning
    case critical
}

public enum LifecycleThermalState: Sendable {
    case nominal
    case fair
    case serious
    case critical
}

public struct TabProtectionReason: OptionSet, Sendable {
    public let rawValue: UInt8

    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    public static let active = Self(rawValue: 1 << 0)
    public static let audibleMedia = Self(rawValue: 1 << 1)
    public static let capture = Self(rawValue: 1 << 2)
    public static let fullscreen = Self(rawValue: 1 << 3)
    public static let pendingUIFlow = Self(rawValue: 1 << 4)
    public static let gracePeriod = Self(rawValue: 1 << 5)
    public static let pictureInPicture = Self(rawValue: 1 << 6)
    public static let unsavedForm = Self(rawValue: 1 << 7)
}

public struct TabLifecycleSnapshot: Sendable {
    public let id: TabID
    public let state: TabLifecycleState
    public let lastInteractionAt: Date
    public let protection: TabProtectionReason
    public let isIdleEvictionProtected: Bool

    public init(
        id: TabID,
        state: TabLifecycleState,
        lastInteractionAt: Date,
        protection: TabProtectionReason,
        isIdleEvictionProtected: Bool = false
    ) {
        self.id = id
        self.state = state
        self.lastInteractionAt = lastInteractionAt
        self.protection = protection
        self.isIdleEvictionProtected = isIdleEvictionProtected
    }
}

public enum TabLifecycleAction: Equatable, Sendable {
    case suspend(TabID)
    case resume(TabID)
    case evict(TabID)
}

public struct TabLifecyclePolicy: Sendable {
    public var backgroundIdleTimeout: TimeInterval

    public init(backgroundIdleTimeout: TimeInterval = 600) {
        self.backgroundIdleTimeout = backgroundIdleTimeout
    }

    public func memoryBudget(
        physicalMemoryBytes: UInt64,
        limitFraction: Double = BrowserMemoryLimitSettings.defaultFraction
    ) -> UInt64 {
        let fraction = BrowserMemoryLimitSettings.normalizedFraction(limitFraction)
        return UInt64(Double(physicalMemoryBytes) * fraction)
    }

    public func actions(
        for tabs: [TabLifecycleSnapshot],
        selectedTabID: TabID?,
        now: Date,
        physicalMemoryBytes: UInt64,
        memoryLimitFraction: Double = BrowserMemoryLimitSettings.defaultFraction,
        browserMemoryBytes: UInt64,
        pressure: MemoryPressureLevel,
        thermalState: LifecycleThermalState,
        applicationIsActive: Bool,
        idleEvictionTimeout: TimeInterval? = nil,
        hotBackgroundTabCount: Int = 4,
        evictOnWarning: Bool = false
    ) -> [TabLifecycleAction] {
        var actions: [TabLifecycleAction] = []

        if let selected = tabs.first(where: { $0.id == selectedTabID }),
           selected.state == .suspended {
            actions.append(.resume(selected.id))
        }

        let resident = tabs.filter { tab in
            switch tab.state {
            case .active, .liveBackground, .suspended, .restoring:
                true
            case .evicted, .crashed:
                false
            }
        }
        let budget = memoryBudget(
            physicalMemoryBytes: physicalMemoryBytes,
            limitFraction: memoryLimitFraction
        )
        let isOverBudget = browserMemoryBytes > budget
        let candidates = resident
            .filter { tab in
                guard tab.id != selectedTabID else { return false }
                var protection = tab.protection
                if pressure != .normal || isOverBudget {
                    protection.remove(.gracePeriod)
                }
                if pressure == .critical {
                    protection.remove(.unsavedForm)
                }
                return protection.isEmpty
            }
            .sorted { lhs, rhs in
                if lhs.lastInteractionAt == rhs.lastInteractionAt {
                    return lhs.id.rawValue.uuidString < rhs.id.rawValue.uuidString
                }
                return lhs.lastInteractionAt < rhs.lastInteractionAt
            }

        var evictedIDs: Set<TabID> = []
        var evictionOrder: [TabID] = []
        func markEvicted(_ id: TabID) {
            if evictedIDs.insert(id).inserted {
                evictionOrder.append(id)
            }
        }

        if pressure == .critical {
            for candidate in candidates {
                markEvicted(candidate.id)
            }
        } else {
            // Protect the N most recently used background tabs from idle/warning eviction.
            let hotBackgroundIDs: Set<TabID>
            if hotBackgroundTabCount <= 0 {
                hotBackgroundIDs = []
            } else if hotBackgroundTabCount >= candidates.count {
                hotBackgroundIDs = Set(candidates.map(\.id))
            } else {
                hotBackgroundIDs = Set(candidates.suffix(hotBackgroundTabCount).map(\.id))
            }

            if isOverBudget {
                // Evict one LRU tab per measurement. WebKit releases content
                // processes asynchronously, so a later sample decides whether
                // another tab must be evicted.
                if let oldest = candidates.first {
                    markEvicted(oldest.id)
                }
            } else if pressure == .warning, evictOnWarning {
                // Warning pressure reclaims one cold background tab outside the hot set.
                let coldCandidates = candidates.filter {
                    !hotBackgroundIDs.contains($0.id) && !$0.isIdleEvictionProtected
                }
                if let oldestCold = coldCandidates.first {
                    markEvicted(oldestCold.id)
                }
            }

            if let idleEvictionTimeout {
                for candidate in candidates where !evictedIDs.contains(candidate.id) {
                    guard !hotBackgroundIDs.contains(candidate.id),
                          !candidate.isIdleEvictionProtected
                    else { continue }
                    if now.timeIntervalSince(candidate.lastInteractionAt) >= idleEvictionTimeout {
                        markEvicted(candidate.id)
                    }
                }
            }
        }

        let shouldSuspendForThermalState: Bool
        switch thermalState {
        case .serious, .critical:
            shouldSuspendForThermalState = true
        case .nominal, .fair:
            shouldSuspendForThermalState = false
        }

        for candidate in candidates where !evictedIDs.contains(candidate.id) {
            let isIdle = now.timeIntervalSince(candidate.lastInteractionAt) >= backgroundIdleTimeout
            if candidate.state == .liveBackground,
               pressure == .warning
                    || !applicationIsActive
                    || shouldSuspendForThermalState
                    || isIdle {
                actions.append(.suspend(candidate.id))
            }
        }
        actions.append(contentsOf: evictionOrder.map { .evict($0) })
        return actions
    }
}
