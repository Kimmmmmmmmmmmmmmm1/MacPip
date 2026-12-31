import AppKit
import SwiftUI

@MainActor
private enum AppIconCache {
    static var icons: [String: NSImage] = [:]

    static func icon(for bundleID: String) -> NSImage? {
        if let cached = icons[bundleID] {
            return cached
        }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return nil
        }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        icons[bundleID] = icon
        return icon
    }
}

struct SettingsWindowView: View {
    private enum SectionTab: String, CaseIterable, Identifiable {
        case general = "일반"
        case appearance = "외형"
        case shortcutsAndRules = "단축키 · 규칙"
        case pro = "MacPip Pro"

        var id: String { rawValue }

        var iconName: String {
            switch self {
            case .general: "gearshape.fill"
            case .appearance: "paintbrush.fill"
            case .shortcutsAndRules: "command.square.fill"
            case .pro: "sparkles"
            }
        }
    }

    @Bindable var controller: WindowHideController
    let onShowOnboarding: () -> Void

    @State private var selectedTab: SectionTab = .general
    @State private var licenseKeyInput: String = ""

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            detailPane
        }
        .frame(width: 600, height: 470)
        .onAppear {
            controller.refreshTrustState()
        }
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: "rectangle.split.2x1.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                Text("MacPip")
                    .font(.subheadline.weight(.bold))
                Spacer()
                if controller.isPro {
                    proBadge
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 14)
            .padding(.bottom, 10)

            ForEach(SectionTab.allCases) { tab in
                sidebarButton(for: tab)
            }

            Spacer()

            HStack {
                Text("v\(appVersion)")
                    .font(.caption2.monospaced())
                    .foregroundStyle(.tertiary)
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 12)
        }
        .padding(.horizontal, 8)
        .frame(width: 168)
        .frame(maxHeight: .infinity)
        .background(.ultraThinMaterial)
    }

    private func sidebarButton(for tab: SectionTab) -> some View {
        let isSelected = selectedTab == tab
        let icon = (tab == .pro && controller.isPro) ? "checkmark.seal.fill" : tab.iconName

        return Button {
            selectedTab = tab
        } label: {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(
                        isSelected
                            ? .white
                            : (tab == .pro && controller.isPro ? .green : .secondary)
                    )
                    .frame(width: 18)

                Text(tab.rawValue)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? .white : .primary)
                    .lineLimit(1)

                Spacer(minLength: 0)

                if tab == .shortcutsAndRules && !controller.isPro {
                    Text("PRO")
                        .font(.system(size: 7.5, weight: .bold, design: .rounded))
                        .foregroundStyle(isSelected ? .white.opacity(0.9) : Color.indigo)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(
                            isSelected ? Color.white.opacity(0.22) : Color.indigo.opacity(0.14),
                            in: Capsule()
                        )
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isSelected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(Color.clear),
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Detail Pane

    private var detailPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                switch selectedTab {
                case .general:
                    sectionHeader(title: "일반", subtitle: "실행 옵션, 반응 지연 및 슬라이드 동작을 조정합니다.")
                    generalTabContent
                case .appearance:
                    sectionHeader(title: "외형", subtitle: "화면 가장자리에 표시되는 미니 아이콘과 배지를 미리 보고 꾸밉니다.")
                    appearanceTabContent
                case .shortcutsAndRules:
                    sectionHeader(title: "단축키 · 규칙", subtitle: "전역 단축키, 앱별 슬롯 기억 및 제외 앱을 관리합니다.")
                    shortcutsAndRulesTabContent
                case .pro:
                    sectionHeader(title: "MacPip Pro", subtitle: "일회성 후원으로 모든 파워 유저 기능을 평생 사용합니다.")
                    proTabContent
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func sectionHeader(title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.title3.weight(.bold))
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.bottom, 2)
    }

    // MARK: - General Tab

    private var generalTabContent: some View {
        let settings = controller.settings

        return VStack(alignment: .leading, spacing: 12) {
            settingsCard {
                Toggle(
                    "로그인 시 자동 실행",
                    isOn: Binding(
                        get: { settings.launchAtLoginState },
                        set: { settings.setLaunchAtLogin($0) }
                    )
                )
                .font(.caption.weight(.medium))

                if let error = settings.launchAtLoginError {
                    Text(error)
                        .font(.caption2)
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                Divider()

                Toggle(
                    "트랙패드 햅틱 피드백",
                    isOn: Binding(
                        get: { settings.hapticFeedbackEnabled },
                        set: { settings.hapticFeedbackEnabled = $0 }
                    )
                )
                .font(.caption.weight(.medium))
            }

            settingsCard {
                VStack(alignment: .leading, spacing: 6) {
                    Text("애니메이션 속도")
                        .font(.caption.weight(.medium))
                    Picker("", selection: Binding(
                        get: { settings.animationSpeed },
                        set: { settings.animationSpeed = $0 }
                    )) {
                        ForEach(AnimationSpeed.allCases) { speed in
                            Text(speed.displayName).tag(speed)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
            }

            settingsCard {
                sliderRow(
                    title: "호버 지연",
                    valueText: String(format: "%.2f초", settings.hoverDelay),
                    value: Binding(get: { settings.hoverDelay }, set: { settings.hoverDelay = $0 }),
                    range: 0.05...0.40,
                    step: 0.05
                )
                sliderRow(
                    title: "자동 숨김 지연",
                    valueText: String(format: "%.2f초", settings.mouseLeaveDelay),
                    value: Binding(get: { settings.mouseLeaveDelay }, set: { settings.mouseLeaveDelay = $0 }),
                    range: 0.10...0.50,
                    step: 0.05
                )
                sliderRow(
                    title: "화면 여백",
                    valueText: "\(Int(settings.revealMargin.rounded()))pt",
                    value: Binding(get: { settings.revealMargin }, set: { settings.revealMargin = $0 }),
                    range: 0...24,
                    step: 2
                )
            }

            HStack {
                Button("기본값 복원") {
                    settings.resetToDefaults()
                }
                .controlSize(.small)

                Button("온보딩 다시 보기") {
                    onShowOnboarding()
                }
                .controlSize(.small)

                Spacer()
            }
        }
    }

    // MARK: - Appearance Tab

    private var appearanceTabContent: some View {
        let settings = controller.settings

        return VStack(alignment: .leading, spacing: 12) {
            MiniIconLivePreviewCard(
                size: settings.miniIconSize,
                opacity: settings.miniIconOpacity,
                style: controller.effectiveMiniIconStyle,
                badgeStyle: controller.effectiveStackBadgeStyle
            )

            settingsCard {
                VStack(alignment: .leading, spacing: 6) {
                    Text("미니 아이콘 크기")
                        .font(.caption.weight(.medium))
                    Picker("", selection: Binding(
                        get: { settings.miniIconSize },
                        set: { settings.miniIconSize = $0 }
                    )) {
                        ForEach(MiniIconSize.allCases) { size in
                            Text(size.displayName).tag(size)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }

                Divider()

                sliderRow(
                    title: "아이콘 투명도",
                    valueText: "\(Int((settings.miniIconOpacity * 100).rounded()))%",
                    value: Binding(get: { settings.miniIconOpacity }, set: { settings.miniIconOpacity = $0 }),
                    range: 0.40...1.00,
                    step: 0.05
                )
            }

            proMiniIconStyleCard
        }
    }

    // MARK: - Shortcuts & Rules Tab

    private var shortcutsAndRulesTabContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !controller.isPro {
                proUpsellInlineBanner
            }
            proShortcutsCard
            proAppSlotRulesCard
            proExcludedAppsCard
        }
    }

    private var proUpsellInlineBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "lock.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.indigo)
            Text("단축키 매핑, 앱별 슬롯 기억, 제외 앱 목록은 MacPip Pro 전용 기능입니다.")
                .font(.caption2)
                .foregroundStyle(.secondary)
            Spacer()
            Button("Pro 열기") {
                selectedTab = .pro
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.mini)
        }
        .padding(10)
        .background(Color.indigo.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.indigo.opacity(0.22), lineWidth: 1)
        )
    }

    // MARK: - Pro Tab

    private var proTabContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            proLicenseCard

            settingsCard {
                Text("Pro 포함 기능")
                    .font(.caption.weight(.bold))

                proFeatureRow(icon: "command", title: "단축키 자유 매핑", subtitle: "숨기기 조합키와 스택 전환 수정자를 자유롭게 지정")
                proFeatureRow(icon: "pin.fill", title: "앱별 슬롯 기억 & 자동 수납", subtitle: "앱마다 고정 슬롯 지정, 단축키/원클릭 일괄 수납")
                proFeatureRow(icon: "paintbrush.fill", title: "미니 아이콘 & 스택 배지 스타일", subtitle: "아이콘 / 알약 탭 / 미니멀 도트 및 배지 테마 선택")
                proFeatureRow(icon: "hand.raised.fill", title: "앱별 제외 목록", subtitle: "게임·디자인 등 특정 앱에서 단축키 자동 무시")
            }
        }
    }

    private func proFeatureRow(icon: String, title: String, subtitle: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.indigo)
                .frame(width: 22, height: 22)
                .background(Color.indigo.opacity(0.12), in: RoundedRectangle(cornerRadius: 6, style: .continuous))

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.caption.weight(.semibold))
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: - Pro Cards

    private var proBadge: some View {
        Text("PRO")
            .font(.system(size: 9, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 1.5)
            .background(
                LinearGradient(
                    colors: [Color.indigo, Color.accentColor],
                    startPoint: .leading,
                    endPoint: .trailing
                ),
                in: Capsule()
            )
    }

    private var proLicenseCard: some View {
        let license = controller.licenseManager

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("라이선스 상태")
                    .font(.caption.weight(.bold))
                proBadge
                Spacer()
                if license.isPro {
                    Button("라이선스 해제") {
                        license.deactivate()
                    }
                    .buttonStyle(.borderless)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
            }

            if license.isPro {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.title3)
                        .foregroundStyle(.green)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Pro 활성화됨 · \(license.holderName ?? "Supporter")")
                            .font(.subheadline.weight(.semibold))
                        if let issuedAt = license.issuedAt {
                            Text("발급일: \(issuedAt) · 오프라인 영구 인증")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } else {
                Text("GitHub Sponsors 일회성 $5 후원으로 평생 사용하는 오프라인 라이선스 키를 받을 수 있습니다.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 6) {
                    TextField("MACPIP-...", text: $licenseKeyInput)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption2.monospaced())
                        .onChange(of: licenseKeyInput) { _, _ in
                            license.clearError()
                        }

                    Button("인증") {
                        if license.activate(licenseKey: licenseKeyInput) {
                            licenseKeyInput = ""
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }

                if let errorMessage = license.errorMessage {
                    Text(errorMessage)
                        .font(.caption2)
                        .foregroundStyle(.red)
                }

                Button {
                    NSWorkspace.shared.open(LicenseManager.sponsorsURL)
                } label: {
                    Label("GitHub Sponsors에서 후원하기", systemImage: "heart.fill")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.pink)
                }
                .buttonStyle(.borderless)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            license.isPro ? Color.green.opacity(0.08) : Color.indigo.opacity(0.08),
            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(
                    license.isPro ? Color.green.opacity(0.30) : Color.indigo.opacity(0.25),
                    lineWidth: 1
                )
        )
    }

    private var proShortcutsCard: some View {
        let settings = controller.settings

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("단축키 매핑")
                    .font(.caption.weight(.semibold))
                proBadge
                Spacer()
                if !controller.isPro {
                    Text("Pro 전용")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("창 숨기기 / 드롭 모드 / 숨기기 해제")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                ShortcutRecorderView(
                    binding: Binding(
                        get: { controller.effectiveDropShortcut },
                        set: { settings.dropShortcut = $0 }
                    ),
                    isEnabled: controller.isPro,
                    onRecordingChanged: { recording in
                        controller.setShortcutRecording(recording)
                    }
                )
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("스택 전환 단축키")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Picker("", selection: Binding(
                    get: { controller.effectiveStackModifier },
                    set: { settings.stackModifier = $0 }
                )) {
                    ForEach(StackModifierPreset.allCases) { preset in
                        Text(preset.displayName).tag(preset)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .controlSize(.small)
                .disabled(!controller.isPro)
            }
        }
        .padding(12)
        .opacity(controller.isPro ? 1.0 : 0.58)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var proAppSlotRulesCard: some View {
        let settings = controller.settings

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("앱별 슬롯 기억")
                    .font(.caption.weight(.semibold))
                proBadge
                Spacer()
                if !controller.isPro {
                    Text("Pro 전용")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }

            Toggle(
                "단축키 누를 때 지정 슬롯으로 바로 수납",
                isOn: Binding(
                    get: { settings.autoStashRuleAppsOnShortcut },
                    set: { settings.autoStashRuleAppsOnShortcut = $0 }
                )
            )
            .font(.caption2.weight(.medium))
            .disabled(!controller.isPro)

            if settings.appSlotRules.isEmpty {
                Text("지정된 규칙이 없습니다. 규칙을 추가하면 단축키 한 번으로 해당 슬롯에 바로 수납됩니다.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 4) {
                    ForEach(settings.appSlotRules) { rule in
                        HStack(spacing: 6) {
                            excludedAppIcon(bundleID: rule.bundleID)
                            Text(rule.appName)
                                .font(.caption2.weight(.medium))
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Picker("", selection: Binding(
                                get: { rule.slot },
                                set: { newSlot in
                                    settings.setSlotRule(
                                        bundleID: rule.bundleID,
                                        appName: rule.appName,
                                        slot: newSlot
                                    )
                                }
                            )) {
                                ForEach(HideSlot.allSlots) { slot in
                                    Text(slot.displayName).tag(slot)
                                }
                            }
                            .pickerStyle(.menu)
                            .labelsHidden()
                            .controlSize(.mini)
                            .frame(width: 96)
                            .disabled(!controller.isPro)

                            Button {
                                settings.removeSlotRule(bundleID: rule.bundleID)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .disabled(!controller.isPro)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(.background.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
                    }
                }
            }

            HStack(spacing: 6) {
                Menu("+ 실행 중인 앱 추가") {
                    let running = controller.runningAppsAvailableForSlotRules()
                    if running.isEmpty {
                        Text("추가할 수 있는 앱이 없습니다")
                    } else {
                        ForEach(running) { app in
                            Button(app.appName) {
                                settings.setSlotRule(
                                    bundleID: app.bundleID,
                                    appName: app.appName,
                                    slot: HideSlot(side: .right, band: .middle)
                                )
                            }
                        }
                    }
                }
                .controlSize(.small)
                .disabled(!controller.isPro)

                Button("+ 앱 선택...") {
                    pickAppForSlotRule()
                }
                .controlSize(.small)
                .disabled(!controller.isPro)

                if !settings.appSlotRules.isEmpty {
                    Spacer(minLength: 0)
                    Button("지금 수납") {
                        controller.autoStashAllRuleApps()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(!controller.isPro)
                }
            }
        }
        .padding(12)
        .opacity(controller.isPro ? 1.0 : 0.58)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var proMiniIconStyleCard: some View {
        let settings = controller.settings

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("스타일 커스텀")
                    .font(.caption.weight(.semibold))
                proBadge
                Spacer()
                if !controller.isPro {
                    Button("Pro 열기") {
                        selectedTab = .pro
                    }
                    .buttonStyle(.borderless)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color.indigo)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("외형 스타일")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Picker("", selection: Binding(
                    get: { controller.effectiveMiniIconStyle },
                    set: { settings.miniIconStyle = $0 }
                )) {
                    ForEach(MiniIconStyle.allCases) { style in
                        Text(style.displayName).tag(style)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .disabled(!controller.isPro)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("스택 배지 스타일")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Picker("", selection: Binding(
                    get: { controller.effectiveStackBadgeStyle },
                    set: { settings.stackBadgeStyle = $0 }
                )) {
                    ForEach(StackBadgeStyle.allCases) { badgeStyle in
                        Text(badgeStyle.displayName).tag(badgeStyle)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .disabled(!controller.isPro)
            }
        }
        .padding(12)
        .opacity(controller.isPro ? 1.0 : 0.58)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var proExcludedAppsCard: some View {
        let settings = controller.settings

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("앱별 제외 목록")
                    .font(.caption.weight(.semibold))
                proBadge
                Spacer()
                if !controller.isPro {
                    Text("Pro 전용")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }

            if settings.excludedApps.isEmpty {
                Text("제외된 앱이 없습니다. 제외된 앱에서는 숨기기 단축키가 동작하지 않습니다.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 4) {
                    ForEach(settings.excludedApps) { excluded in
                        HStack(spacing: 6) {
                            excludedAppIcon(bundleID: excluded.bundleID)
                            Text(excluded.appName)
                                .font(.caption2.weight(.medium))
                                .lineLimit(1)
                            Spacer()
                            Button {
                                settings.removeExcludedApp(bundleID: excluded.bundleID)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .disabled(!controller.isPro)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(.background.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
                    }
                }
            }

            HStack(spacing: 8) {
                Menu("+ 실행 중인 앱 추가") {
                    let running = controller.runningRegularApps()
                    if running.isEmpty {
                        Text("추가할 수 있는 앱이 없습니다")
                    } else {
                        ForEach(running) { app in
                            Button(app.appName) {
                                settings.addExcludedApp(app)
                            }
                        }
                    }
                }
                .controlSize(.small)
                .disabled(!controller.isPro)

                Button("+ 앱 선택...") {
                    pickAppToExclude()
                }
                .controlSize(.small)
                .disabled(!controller.isPro)
            }
        }
        .padding(12)
        .opacity(controller.isPro ? 1.0 : 0.58)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: - Helpers

    private func settingsCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            content()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    @ViewBuilder
    private func excludedAppIcon(bundleID: String) -> some View {
        if let icon = AppIconCache.icon(for: bundleID) {
            Image(nsImage: icon)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 16, height: 16)
        } else {
            Image(systemName: "app.dashed")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .frame(width: 16, height: 16)
        }
    }

    private func pickApp(title: String) -> ExcludedApp? {
        let panel = NSOpenPanel()
        panel.title = title
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")

        guard panel.runModal() == .OK,
              let url = panel.url,
              let bundle = Bundle(url: url),
              let bundleID = bundle.bundleIdentifier else {
            return nil
        }
        let appName = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? url.deletingPathExtension().lastPathComponent
        return ExcludedApp(bundleID: bundleID, appName: appName)
    }

    private func pickAppToExclude() {
        if let app = pickApp(title: "제외할 앱 선택") {
            controller.settings.addExcludedApp(app)
        }
    }

    private func pickAppForSlotRule() {
        if let app = pickApp(title: "슬롯을 기억할 앱 선택") {
            controller.settings.setSlotRule(
                bundleID: app.bundleID,
                appName: app.appName,
                slot: HideSlot(side: .right, band: .middle)
            )
        }
    }

    private func sliderRow(
        title: String,
        valueText: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double
    ) -> some View {
        VStack(spacing: 2) {
            HStack {
                Text(title)
                    .font(.caption.weight(.medium))
                Spacer()
                Text(valueText)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Slider(value: value, in: range, step: step)
                .controlSize(.mini)
        }
    }
}

private struct MiniIconLivePreviewCard: View {
    let size: MiniIconSize
    let opacity: Double
    let style: MiniIconStyle
    let badgeStyle: StackBadgeStyle

    @State private var isHoveringEdge = false

    private var iconDimension: CGFloat { size.iconDimension }

    var body: some View {
        ZStack(alignment: .trailing) {
            LinearGradient(
                colors: [
                    Color(red: 0.11, green: 0.14, blue: 0.22),
                    Color(red: 0.17, green: 0.24, blue: 0.38)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            VStack(alignment: .leading, spacing: 3) {
                Text("실시간 미리보기")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.92))
                Text(isHoveringEdge ? "호버 상태 · 확장됨" : "오른쪽 가장자리에 마우스를 올려 보세요")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.62))
            }
            .padding(.leading, 14)
            .frame(maxWidth: .infinity, alignment: .leading)

            previewIndicator
                .animation(.spring(response: 0.22, dampingFraction: 0.74), value: isHoveringEdge)
                .onHover { hovering in
                    isHoveringEdge = hovering
                }
        }
        .frame(height: 82)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.16), lineWidth: 1)
        )
    }

    private var sampleIconWithBadge: some View {
        ZStack(alignment: .bottomTrailing) {
            RoundedRectangle(cornerRadius: iconDimension * 0.24, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(red: 0.22, green: 0.56, blue: 0.98), Color(red: 0.35, green: 0.34, blue: 0.84)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: iconDimension, height: iconDimension)
                .overlay(
                    Image(systemName: "message.fill")
                        .font(.system(size: iconDimension * 0.48, weight: .semibold))
                        .foregroundStyle(.white)
                )
                .shadow(color: Color.black.opacity(0.32), radius: 3, y: 1)

            switch badgeStyle {
            case .accent:
                Text("3")
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(width: 14, height: 14)
                    .background(Color.accentColor, in: Circle())
                    .offset(x: 3, y: 3)
            case .monochrome:
                Text("3")
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(width: 14, height: 14)
                    .background(Color.black.opacity(0.75), in: Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.28), lineWidth: 0.5))
                    .offset(x: 3, y: 3)
            case .hidden:
                EmptyView()
            }
        }
    }

    @ViewBuilder
    private var previewIndicator: some View {
        let pillShape = UnevenRoundedRectangle(
            topLeadingRadius: 12,
            bottomLeadingRadius: 12,
            bottomTrailingRadius: 0,
            topTrailingRadius: 0,
            style: .continuous
        )

        switch style {
        case .iconOnly:
            sampleIconWithBadge
                .scaleEffect(isHoveringEdge ? 1.15 : 1.0)
                .opacity(isHoveringEdge ? 1.0 : opacity)
                .padding(.trailing, 4)
        case .pillTab:
            ZStack {
                pillShape
                    .fill(.ultraThinMaterial)
                    .overlay(pillShape.strokeBorder(Color.white.opacity(0.24), lineWidth: 0.75))
                    .shadow(color: Color.black.opacity(0.25), radius: 4, y: 1)
                sampleIconWithBadge
                    .scaleEffect(isHoveringEdge ? 1.08 : 1.0)
            }
            .frame(width: iconDimension + 14, height: iconDimension + 18)
            .opacity(isHoveringEdge ? 1.0 : opacity)
        case .minimalDot:
            ZStack(alignment: .trailing) {
                if isHoveringEdge {
                    sampleIconWithBadge
                        .padding(.trailing, 6)
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                } else {
                    Capsule(style: .continuous)
                        .fill(Color.accentColor.opacity(0.92))
                        .frame(width: 5, height: 28)
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(Color.white.opacity(0.35), lineWidth: 0.5)
                        )
                        .shadow(color: Color.black.opacity(0.3), radius: 2, y: 1)
                        .padding(.trailing, 2)
                        .opacity(opacity)
                        .transition(.opacity)
                }
            }
            .frame(width: iconDimension + 16, height: iconDimension + 18, alignment: .trailing)
            .contentShape(Rectangle())
        }
    }
}

@MainActor
final class SettingsWindowController {
    private var window: NSWindow?

    func show(controller: WindowHideController, onShowOnboarding: @escaping () -> Void) {
        if let existing = window {
            NSApp.activate()
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let view = SettingsWindowView(
            controller: controller,
            onShowOnboarding: onShowOnboarding
        )
        let hostingController = NSHostingController(rootView: view)
        let newWindow = NSWindow(contentViewController: hostingController)
        newWindow.title = "MacPip 설정"
        newWindow.styleMask = [.titled, .closable, .miniaturizable]
        newWindow.titlebarAppearsTransparent = false
        newWindow.collectionBehavior = [.moveToActiveSpace]
        newWindow.isReleasedWhenClosed = false
        newWindow.center()
        newWindow.makeKeyAndOrderFront(nil)
        NSApp.activate()

        self.window = newWindow
    }
}
