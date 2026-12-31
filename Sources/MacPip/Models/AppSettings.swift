import Foundation
import Observation
import ServiceManagement

enum AnimationSpeed: String, CaseIterable, Identifiable, Sendable {
    case fast
    case normal
    case smooth

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .fast: "빠르게"
        case .normal: "보통"
        case .smooth: "부드럽게"
        }
    }

    var revealDuration: TimeInterval {
        switch self {
        case .fast: 0.16
        case .normal: 0.26
        case .smooth: 0.36
        }
    }

    var hideDuration: TimeInterval {
        switch self {
        case .fast: 0.14
        case .normal: 0.24
        case .smooth: 0.32
        }
    }
}

enum MiniIconSize: String, CaseIterable, Identifiable, Sendable {
    case small
    case medium
    case large

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .small: "작게"
        case .medium: "보통"
        case .large: "크게"
        }
    }

    var iconDimension: CGFloat {
        switch self {
        case .small: 20
        case .medium: 24
        case .large: 30
        }
    }

    var panelDimension: CGFloat {
        iconDimension + 10
    }
}

struct AppSlotRule: Codable, Equatable, Identifiable, Hashable, Sendable {
    let bundleID: String
    let appName: String
    var slot: HideSlot

    var id: String { bundleID }
}

enum MiniIconStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case iconOnly
    case pillTab
    case minimalDot

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .iconOnly: "아이콘"
        case .pillTab: "알약 탭"
        case .minimalDot: "미니멀 도트"
        }
    }
}

enum StackBadgeStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case accent
    case monochrome
    case hidden

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .accent: "강조색"
        case .monochrome: "모노크롬"
        case .hidden: "숨김"
        }
    }
}

@Observable
@MainActor
final class AppSettings {
    private enum Keys {
        static let hoverDelay = "settings.hoverDelay"
        static let mouseLeaveDelay = "settings.mouseLeaveDelay"
        static let revealMargin = "settings.revealMargin"
        static let animationSpeed = "settings.animationSpeed"
        static let miniIconSize = "settings.miniIconSize"
        static let miniIconOpacity = "settings.miniIconOpacity"
        static let hapticFeedbackEnabled = "settings.hapticFeedbackEnabled"
        static let dropShortcut = "settings.dropShortcut"
        static let stackModifier = "settings.stackModifier"
        static let excludedApps = "settings.excludedApps"
        static let appSlotRules = "settings.appSlotRules"
        static let autoStashRuleAppsOnShortcut = "settings.autoStashRuleAppsOnShortcut"
        static let miniIconStyle = "settings.miniIconStyle"
        static let stackBadgeStyle = "settings.stackBadgeStyle"
    }

    private let defaults: UserDefaults
    private var isLoading = false

    @ObservationIgnored
    var onChange: (() -> Void)?

    var isPaused: Bool = false {
        didSet {
            guard !isLoading else { return }
            onChange?()
        }
    }

    var hoverDelay: Double {
        didSet {
            let clamped = min(max(hoverDelay, 0.05), 0.40)
            if hoverDelay != clamped { hoverDelay = clamped; return }
            guard !isLoading else { return }
            defaults.set(hoverDelay, forKey: Keys.hoverDelay)
            onChange?()
        }
    }

    var mouseLeaveDelay: Double {
        didSet {
            let clamped = min(max(mouseLeaveDelay, 0.10), 0.50)
            if mouseLeaveDelay != clamped { mouseLeaveDelay = clamped; return }
            guard !isLoading else { return }
            defaults.set(mouseLeaveDelay, forKey: Keys.mouseLeaveDelay)
            onChange?()
        }
    }

    var revealMargin: Double {
        didSet {
            let clamped = min(max(revealMargin, 0.0), 24.0)
            if revealMargin != clamped { revealMargin = clamped; return }
            guard !isLoading else { return }
            defaults.set(revealMargin, forKey: Keys.revealMargin)
            onChange?()
        }
    }

    var animationSpeed: AnimationSpeed {
        didSet {
            guard !isLoading else { return }
            defaults.set(animationSpeed.rawValue, forKey: Keys.animationSpeed)
            onChange?()
        }
    }

    var miniIconSize: MiniIconSize {
        didSet {
            guard !isLoading else { return }
            defaults.set(miniIconSize.rawValue, forKey: Keys.miniIconSize)
            onChange?()
        }
    }

    var miniIconOpacity: Double {
        didSet {
            let clamped = min(max(miniIconOpacity, 0.40), 1.0)
            if miniIconOpacity != clamped { miniIconOpacity = clamped; return }
            guard !isLoading else { return }
            defaults.set(miniIconOpacity, forKey: Keys.miniIconOpacity)
            onChange?()
        }
    }

    var hapticFeedbackEnabled: Bool {
        didSet {
            guard !isLoading else { return }
            defaults.set(hapticFeedbackEnabled, forKey: Keys.hapticFeedbackEnabled)
            onChange?()
        }
    }

    var dropShortcut: ShortcutBinding {
        didSet {
            guard !isLoading else { return }
            if let data = try? JSONEncoder().encode(dropShortcut) {
                defaults.set(data, forKey: Keys.dropShortcut)
            }
            onChange?()
        }
    }

    var stackModifier: StackModifierPreset {
        didSet {
            guard !isLoading else { return }
            defaults.set(stackModifier.rawValue, forKey: Keys.stackModifier)
            onChange?()
        }
    }

    var excludedApps: [ExcludedApp] {
        didSet {
            guard !isLoading else { return }
            if let data = try? JSONEncoder().encode(excludedApps) {
                defaults.set(data, forKey: Keys.excludedApps)
            }
            onChange?()
        }
    }

    var appSlotRules: [AppSlotRule] {
        didSet {
            guard !isLoading else { return }
            if let data = try? JSONEncoder().encode(appSlotRules) {
                defaults.set(data, forKey: Keys.appSlotRules)
            }
            onChange?()
        }
    }

    var autoStashRuleAppsOnShortcut: Bool {
        didSet {
            guard !isLoading else { return }
            defaults.set(autoStashRuleAppsOnShortcut, forKey: Keys.autoStashRuleAppsOnShortcut)
            onChange?()
        }
    }

    var miniIconStyle: MiniIconStyle {
        didSet {
            guard !isLoading else { return }
            defaults.set(miniIconStyle.rawValue, forKey: Keys.miniIconStyle)
            onChange?()
        }
    }

    var stackBadgeStyle: StackBadgeStyle {
        didSet {
            guard !isLoading else { return }
            defaults.set(stackBadgeStyle.rawValue, forKey: Keys.stackBadgeStyle)
            onChange?()
        }
    }

    private(set) var launchAtLoginError: String?
    var launchAtLoginState: Bool = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        isLoading = true

        if defaults.object(forKey: Keys.hoverDelay) != nil {
            self.hoverDelay = min(max(defaults.double(forKey: Keys.hoverDelay), 0.05), 0.40)
        } else {
            self.hoverDelay = 0.15
        }

        if defaults.object(forKey: Keys.mouseLeaveDelay) != nil {
            self.mouseLeaveDelay = min(max(defaults.double(forKey: Keys.mouseLeaveDelay), 0.10), 0.50)
        } else {
            self.mouseLeaveDelay = 0.15
        }

        if defaults.object(forKey: Keys.revealMargin) != nil {
            self.revealMargin = min(max(defaults.double(forKey: Keys.revealMargin), 0.0), 24.0)
        } else {
            self.revealMargin = 12.0
        }

        if let rawSpeed = defaults.string(forKey: Keys.animationSpeed),
           let speed = AnimationSpeed(rawValue: rawSpeed) {
            self.animationSpeed = speed
        } else {
            self.animationSpeed = .normal
        }

        if let rawSize = defaults.string(forKey: Keys.miniIconSize),
           let size = MiniIconSize(rawValue: rawSize) {
            self.miniIconSize = size
        } else {
            self.miniIconSize = .medium
        }

        if defaults.object(forKey: Keys.miniIconOpacity) != nil {
            self.miniIconOpacity = min(max(defaults.double(forKey: Keys.miniIconOpacity), 0.40), 1.0)
        } else {
            self.miniIconOpacity = 0.95
        }

        if defaults.object(forKey: Keys.hapticFeedbackEnabled) != nil {
            self.hapticFeedbackEnabled = defaults.bool(forKey: Keys.hapticFeedbackEnabled)
        } else {
            self.hapticFeedbackEnabled = true
        }

        if let data = defaults.data(forKey: Keys.dropShortcut),
           let decoded = try? JSONDecoder().decode(ShortcutBinding.self, from: data) {
            self.dropShortcut = decoded
        } else {
            self.dropShortcut = .defaultDropShortcut
        }

        if let rawStack = defaults.string(forKey: Keys.stackModifier),
           let preset = StackModifierPreset(rawValue: rawStack) {
            self.stackModifier = preset
        } else {
            self.stackModifier = .command
        }

        if let data = defaults.data(forKey: Keys.excludedApps),
           let decoded = try? JSONDecoder().decode([ExcludedApp].self, from: data) {
            self.excludedApps = decoded
        } else {
            self.excludedApps = []
        }

        if let data = defaults.data(forKey: Keys.appSlotRules),
           let decoded = try? JSONDecoder().decode([AppSlotRule].self, from: data) {
            self.appSlotRules = decoded
        } else {
            self.appSlotRules = []
        }

        if defaults.object(forKey: Keys.autoStashRuleAppsOnShortcut) != nil {
            self.autoStashRuleAppsOnShortcut = defaults.bool(forKey: Keys.autoStashRuleAppsOnShortcut)
        } else {
            self.autoStashRuleAppsOnShortcut = true
        }

        if let rawStyle = defaults.string(forKey: Keys.miniIconStyle),
           let style = MiniIconStyle(rawValue: rawStyle) {
            self.miniIconStyle = style
        } else {
            self.miniIconStyle = .iconOnly
        }

        if let rawBadge = defaults.string(forKey: Keys.stackBadgeStyle),
           let badge = StackBadgeStyle(rawValue: rawBadge) {
            self.stackBadgeStyle = badge
        } else {
            self.stackBadgeStyle = .accent
        }

        self.launchAtLoginState = SMAppService.mainApp.status == .enabled
        isLoading = false
    }

    func setSlotRule(bundleID: String, appName: String, slot: HideSlot) {
        if let index = appSlotRules.firstIndex(where: { $0.bundleID == bundleID }) {
            appSlotRules[index] = AppSlotRule(bundleID: bundleID, appName: appName, slot: slot)
        } else {
            appSlotRules.append(AppSlotRule(bundleID: bundleID, appName: appName, slot: slot))
        }
        appSlotRules.sort { $0.appName.localizedStandardCompare($1.appName) == .orderedAscending }
    }

    func removeSlotRule(bundleID: String) {
        appSlotRules.removeAll { $0.bundleID == bundleID }
    }

    func slotRule(for bundleID: String?) -> AppSlotRule? {
        guard let bundleID, !bundleID.isEmpty else { return nil }
        return appSlotRules.first { $0.bundleID == bundleID }
    }

    func addExcludedApp(_ app: ExcludedApp) {
        guard !excludedApps.contains(where: { $0.bundleID == app.bundleID }) else { return }
        excludedApps.append(app)
        excludedApps.sort { $0.appName.localizedStandardCompare($1.appName) == .orderedAscending }
    }

    func removeExcludedApp(bundleID: String) {
        excludedApps.removeAll { $0.bundleID == bundleID }
    }

    func isExcluded(bundleID: String?) -> Bool {
        guard let bundleID, !bundleID.isEmpty else { return false }
        return excludedApps.contains { $0.bundleID == bundleID }
    }

    func refreshLaunchAtLoginStatus() {
        launchAtLoginState = SMAppService.mainApp.status == .enabled
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        launchAtLoginError = nil
        do {
            if enabled {
                if SMAppService.mainApp.status != .enabled {
                    try SMAppService.mainApp.register()
                }
            } else {
                if SMAppService.mainApp.status == .enabled {
                    try SMAppService.mainApp.unregister()
                }
            }
            launchAtLoginState = SMAppService.mainApp.status == .enabled
        } catch {
            launchAtLoginState = SMAppService.mainApp.status == .enabled
            launchAtLoginError = "로그인 항목 설정 실패: \(error.localizedDescription)"
        }
    }

    func resetToDefaults() {
        isLoading = true
        hoverDelay = 0.15
        mouseLeaveDelay = 0.15
        revealMargin = 12.0
        animationSpeed = .normal
        miniIconSize = .medium
        miniIconOpacity = 0.95
        hapticFeedbackEnabled = true
        dropShortcut = .defaultDropShortcut
        stackModifier = .command
        autoStashRuleAppsOnShortcut = true
        miniIconStyle = .iconOnly
        stackBadgeStyle = .accent
        isLoading = false

        defaults.set(hoverDelay, forKey: Keys.hoverDelay)
        defaults.set(mouseLeaveDelay, forKey: Keys.mouseLeaveDelay)
        defaults.set(revealMargin, forKey: Keys.revealMargin)
        defaults.set(animationSpeed.rawValue, forKey: Keys.animationSpeed)
        defaults.set(miniIconSize.rawValue, forKey: Keys.miniIconSize)
        defaults.set(miniIconOpacity, forKey: Keys.miniIconOpacity)
        defaults.set(hapticFeedbackEnabled, forKey: Keys.hapticFeedbackEnabled)
        if let data = try? JSONEncoder().encode(dropShortcut) {
            defaults.set(data, forKey: Keys.dropShortcut)
        }
        defaults.set(stackModifier.rawValue, forKey: Keys.stackModifier)
        defaults.set(autoStashRuleAppsOnShortcut, forKey: Keys.autoStashRuleAppsOnShortcut)
        defaults.set(miniIconStyle.rawValue, forKey: Keys.miniIconStyle)
        defaults.set(stackBadgeStyle.rawValue, forKey: Keys.stackBadgeStyle)

        onChange?()
    }
}
