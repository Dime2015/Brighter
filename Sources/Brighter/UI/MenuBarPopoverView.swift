import AppKit
import SwiftUI

/// Lunar-7-inspired multi-display menu bar popover:
/// - Compact top bar with quick Display Routing Mode switcher (Follow Cursor / Sync All / Lock), Stay-Awake trigger, and Settings
/// - Live Stay-Awake countdown banner when active
/// - Clean stacked floating display cards (1 card on laptop alone; multi-card stack when Studio Display / Dell is connected)
struct MenuBarPopoverView: View {
    @ObservedObject var controller: BrighterController
    var onOpenSettings: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 9) {
            topUtilityBar

            if !controller.isAccessibilityGranted {
                accessibilityBanner
            }

            if controller.stayAwakeState.isActive {
                stayAwakeActiveBanner
            }

            ForEach(controller.displays) { display in
                displayCard(for: display)
            }

            if !controller.conflictingApps.isEmpty {
                conflictStrip
            }
        }
        .padding(10)
        .frame(width: 360)
        .background(BrighterTheme.outerSurface(scheme))
    }

    // MARK: - Top Utility Bar

    private var topUtilityBar: some View {
        HStack(spacing: 6) {
            // Clickable Routing Mode menu pill (when multi-display) or shortcut badge (single display)
            Menu {
                ForEach(DisplayRoutingMode.allCases) { mode in
                    Button {
                        controller.preferences.routingMode = mode
                        if mode == .locked && controller.preferences.lockedDisplayKey == nil {
                            controller.preferences.lockedDisplayKey = controller.primaryDisplay?.persistentKey
                        }
                    } label: {
                        HStack {
                            Text(mode.displayName)
                            if controller.preferences.routingMode == mode {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
                if controller.preferences.routingMode == .locked && controller.displays.count > 1 {
                    Divider()
                    ForEach(controller.displays) { d in
                        Button {
                            controller.preferences.lockedDisplayKey = d.persistentKey
                        } label: {
                            HStack {
                                Text("锁定：\(d.name)")
                                if controller.preferences.lockedDisplayKey == d.persistentKey {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Circle()
                        .fill(controller.isKeyTapActive ? BrighterTheme.accent(scheme) : BrighterTheme.inkSecondary(scheme))
                        .frame(width: 6, height: 6)
                    Text(routingPillTitle)
                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                        .foregroundStyle(BrighterTheme.inkPrimary(scheme).opacity(0.86))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(BrighterTheme.inkSecondary(scheme))
                }
                .padding(.horizontal, 10)
                .frame(height: 24)
                .background(Capsule().fill(BrighterTheme.pillSurface(scheme)))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()

            Spacer(minLength: 4)

            // Quick Stay-Awake 3-state cycle button
            Button {
                controller.cycleStayAwake(showHUD: false)
            } label: {
                Image(systemName: controller.stayAwakeState.isActive ? "moon.zzz.fill" : "cup.and.saucer")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(
                        controller.stayAwakeState.isActive
                            ? BrighterTheme.accentDeep(scheme)
                            : BrighterTheme.inkPrimary(scheme).opacity(0.82)
                    )
                    .frame(width: 24, height: 24)
                    .background(
                        Circle().fill(
                            controller.stayAwakeState.isActive
                                ? BrighterTheme.accentWash(scheme)
                                : BrighterTheme.pillSurface(scheme)
                        )
                    )
            }
            .buttonStyle(.plain)
            .help("防休眠息屏三态切换（\(controller.preferences.stayAwakeHotkey.displayString)）")

            // Settings pill button
            Button(action: onOpenSettings) {
                HStack(spacing: 4) {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 10, weight: .semibold))
                    Text("设置")
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .foregroundStyle(BrighterTheme.inkPrimary(scheme).opacity(0.85))
                .padding(.horizontal, 10)
                .frame(height: 24)
                .background(Capsule().fill(BrighterTheme.pillSurface(scheme)))
            }
            .buttonStyle(.plain)

            // Overflow ••• circular menu
            ZStack {
                Circle()
                    .fill(BrighterTheme.pillSurface(scheme))
                    .frame(width: 24, height: 24)
                Menu {
                    Toggle("开机自启", isOn: Binding(
                        get: { controller.launchAtLogin },
                        set: { controller.setLaunchAtLogin($0) }
                    ))
                    Divider()
                    Button("防休眠息屏切换 (\(controller.preferences.stayAwakeHotkey.displayString))") {
                        controller.cycleStayAwake(showHUD: true)
                    }
                    Button("重新扫描显示器") {
                        controller.refreshDisplays(initialSync: false)
                    }
                    Divider()
                    Button("打开设置…") {
                        onOpenSettings()
                    }
                    Button("退出 Brighter") {
                        controller.shutdownAndRestore()
                        NSApp.terminate(nil)
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(BrighterTheme.inkPrimary(scheme).opacity(0.8))
                        .frame(width: 24, height: 24)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
            }
        }
    }

    private var routingPillTitle: String {
        guard controller.isKeyTapActive else { return "待授权 F1/F2" }
        switch controller.preferences.routingMode {
        case .followCursor:
            return controller.displays.count > 1 ? "跟随鼠标" : "⇧F1 灭屏 · ⇧F2 直达"
        case .syncAll:
            return "多屏联动"
        case .locked:
            if let key = controller.preferences.lockedDisplayKey,
               let match = controller.displays.first(where: { $0.persistentKey == key }) {
                return "锁定 \(match.name)"
            }
            return "锁定单屏"
        }
    }

    // MARK: - Stay-Awake Active Status Banner

    private var stayAwakeActiveBanner: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(BrighterTheme.accent(scheme))
                .frame(width: 6, height: 6)
            Text(controller.stayAwakeState.badgeTitle)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(BrighterTheme.accentDeep(scheme))
            Text(controller.stayAwakeFormattedRemaining)
                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(BrighterTheme.inkSecondary(scheme))

            Spacer()

            Button(controller.stayAwakeState == .dimKeepAwake ? "息屏" : "恢复") {
                controller.cycleStayAwake(showHUD: false)
            }
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(Color.white)
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .background(Capsule().fill(BrighterTheme.accent(scheme)))
            .buttonStyle(.plain)

            if controller.stayAwakeState == .dimKeepAwake {
                Button("取消") {
                    controller.exitStayAwakeAndRestore(showHUD: false)
                }
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(BrighterTheme.inkSecondary(scheme))
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(BrighterTheme.accentWash(scheme))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(BrighterTheme.accent(scheme).opacity(0.28), lineWidth: 0.7)
                )
        )
    }

    // MARK: - Display Card (Rendered per connected display)

    private func displayCard(for display: ManagedDisplay) -> some View {
        let zone = display.zone
        let customXDR = Int(round(controller.preferences.jumpXDRNits))
        let level = controller.nearestLevel(for: display)
        let maxLv = controller.maxLevel(for: display)

        return VStack(spacing: 11) {
            HStack(alignment: .center, spacing: 6) {
                Text(display.name)
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    .foregroundStyle(BrighterTheme.inkPrimary(scheme))
                    .lineLimit(1)

                Text(display.supportsXDR ? zone.displayBadge : display.backend.badgeText)
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(BrighterTheme.zoneAccent(for: zone, scheme: scheme))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)

                Text("· \(level)/\(maxLv)")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(BrighterTheme.inkSecondary(scheme))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)

                Spacer()

                Button {
                    if zone == .off {
                        controller.setLevel(min(maxLv, 6), for: display.displayID, animated: true, showHUD: false)
                    } else {
                        controller.jumpToBlackout(for: display.displayID)
                    }
                } label: {
                    Image(systemName: "power")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Color.white)
                        .frame(width: 21, height: 21)
                        .background(
                            Circle().fill(
                                zone == .off
                                    ? BrighterTheme.inkSecondary(scheme)
                                    : BrighterTheme.blackoutRed
                            )
                        )
                }
                .buttonStyle(.plain)
                .help(zone == .off ? "恢复点亮屏幕" : "息屏 (0)")
            }

            HStack(alignment: .center, spacing: 10) {
                PlumpSunIcon(zone: zone, size: 15)
                    .padding(.top, 5)

                PrecisionRulerSlider(controller: controller, display: display, compact: false)

                VStack(alignment: .trailing, spacing: 1) {
                    Text(primaryNumeral(for: display))
                        .font(.system(size: 24, weight: .regular, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(
                            zone == .off
                                ? BrighterTheme.inkSecondary(scheme)
                                : BrighterTheme.accent(scheme)
                        )
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)

                    Text(secondaryUnit(for: display))
                        .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(BrighterTheme.inkSecondary(scheme))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .frame(minWidth: 66, alignment: .trailing)
                .padding(.top, 2)
            }

            // Preset pills tailored to XDR vs SDR displays
            HStack(spacing: 6) {
                if display.supportsXDR {
                    softPresetPill(title: "灭屏", isActive: zone == .off) {
                        controller.jumpToBlackout(for: display.displayID)
                    }
                    softPresetPill(title: "600 SDR", isActive: zone == .sdrMax) {
                        controller.jumpToSDRMax(for: display.displayID)
                    }
                    softPresetPill(
                        title: customXDR >= 1585 ? "XDR" : "\(customXDR)",
                        isActive: zone == .xdr && abs(display.targetNits - controller.preferences.jumpXDRNits) <= 15
                    ) {
                        controller.jumpToCustomXDR(for: display.displayID)
                    }
                    softPresetPill(title: "满 XDR", isActive: zone == .xdrMax) {
                        controller.jumpToMaxXDR(for: display.displayID)
                    }
                } else {
                    softPresetPill(title: "灭屏", isActive: zone == .off) {
                        controller.jumpToBlackout(for: display.displayID)
                    }
                    softPresetPill(title: "35%", isActive: abs(display.targetSDRPercent - 35) <= 4) {
                        let nits = BrightnessCurve.nits(forPerceptualCoordinate: 0.35)
                        controller.setTargetNits(nits, for: display.displayID, animated: true, showHUD: false)
                    }
                    softPresetPill(title: "70%", isActive: abs(display.targetSDRPercent - 70) <= 4) {
                        let nits = BrightnessCurve.nits(forPerceptualCoordinate: 0.70)
                        controller.setTargetNits(nits, for: display.displayID, animated: true, showHUD: false)
                    }
                    softPresetPill(title: "100%", isActive: zone == .sdrMax) {
                        controller.jumpToSDRMax(for: display.displayID)
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(BrighterTheme.cardSurface(scheme))
                .overlay(
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .strokeBorder(BrighterTheme.hairline(scheme), lineWidth: 0.7)
                )
        )
    }

    private func primaryNumeral(for d: ManagedDisplay) -> String {
        if d.targetNits <= 0.5 { return "0" }
        if !d.knowsExactNits {
            return "\(d.targetSDRPercent)%"
        }
        if d.supportsXDR && d.targetNits >= BrightnessCurve.xdrPeakNits - 15.0 { return "MAX" }
        return "\(Int(round(d.targetNits)))"
    }

    private func secondaryUnit(for d: ManagedDisplay) -> String {
        if d.targetNits <= 0.5 { return "OFF" }
        if !d.knowsExactNits { return d.backend.badgeText }
        if d.supportsXDR && d.targetNits >= BrightnessCurve.xdrPeakNits - 15.0 { return "1600 peak" }
        return "≈ nits"
    }

    private func softPresetPill(title: String, isActive: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4.5) {
                if isActive {
                    Circle()
                        .fill(BrighterTheme.accent(scheme))
                        .frame(width: 5, height: 5)
                }
                Text(title)
                    .font(.system(size: 10.5, weight: isActive ? .semibold : .medium, design: .rounded))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .foregroundStyle(
                isActive
                    ? BrighterTheme.accentDeep(scheme)
                    : BrighterTheme.inkPrimary(scheme).opacity(0.76)
            )
            .frame(maxWidth: .infinity)
            .frame(height: 24)
            .background(
                Capsule()
                    .fill(isActive ? BrighterTheme.accentWash(scheme) : BrighterTheme.pillSurface(scheme).opacity(0.7))
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Compact Banners

    private var accessibilityBanner: some View {
        HStack(spacing: 8) {
            Text("需辅助功能权限以接管 F1 / F2")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(BrighterTheme.inkPrimary(scheme))
                .lineLimit(1)
            Spacer()
            Button("去授权") {
                controller.refreshAccessibilityAndStartTap(promptIfNeeded: true)
                controller.openAccessibilitySettings()
            }
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(Color.white)
            .padding(.horizontal, 9)
            .padding(.vertical, 3.5)
            .background(Capsule().fill(BrighterTheme.accent(scheme)))
            .buttonStyle(.plain)
            .fixedSize()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(BrighterTheme.accentWash(scheme))
        )
    }

    private var conflictStrip: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(BrighterTheme.accent(scheme))
                .frame(width: 5, height: 5)
            Text("检测到 \(controller.conflictingApps.joined(separator: "、")) 运行中，建议先退出避免冲突")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(BrighterTheme.inkSecondary(scheme))
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
    }
}
