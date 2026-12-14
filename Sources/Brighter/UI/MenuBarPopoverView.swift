import AppKit
import SwiftUI

/// Jewel-like Lunar-7-inspired menu bar popover:
/// warm alabaster / smoked-espresso outer shell, crisp floating Built-in Display card,
/// graduated precision ruler dial, generous non-wrapping Hermès-terracotta numeral,
/// and soft-washed tactile preset pills.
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

            displayCard

            if !controller.conflictingApps.isEmpty {
                conflictStrip
            }
        }
        .padding(10)
        .frame(width: 354)
        .background(BrighterTheme.outerSurface(scheme))
    }

    // MARK: - Top Utility Pill Row (Inspired by Lunar 7's Manual / Settings / ••• header)

    private var topUtilityBar: some View {
        let mod = controller.preferences.jumpModifier.symbol
        return HStack(spacing: 6) {
            // Left mode/shortcut indicator pill
            HStack(spacing: 5) {
                Circle()
                    .fill(controller.isKeyTapActive ? BrighterTheme.accent(scheme) : BrighterTheme.inkSecondary(scheme))
                    .frame(width: 6, height: 6)
                Text(controller.isKeyTapActive ? "\(mod)F1 灭屏 · \(mod)F2 直达" : "待授权 F1/F2")
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(BrighterTheme.inkPrimary(scheme).opacity(0.85))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, 10)
            .frame(height: 24)
            .background(Capsule().fill(BrighterTheme.pillSurface(scheme)))

            Spacer(minLength: 4)

            // Settings pill button (opens dedicated Lunar-style Settings Window)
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

            // Overflow ••• menu (Launch at Login / Quit) with matching circular pill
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

    // MARK: - Main Floating Display Card (Lunar 7's iconic white ivory card!)

    private var displayCard: some View {
        let zone = controller.currentZone
        let customXDR = Int(round(controller.preferences.jumpXDRNits))

        return VStack(spacing: 12) {
            // Card Header: Built-in XDR + Level + Blackout Power Circle
            HStack(alignment: .center, spacing: 6) {
                Text("Built-in")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(BrighterTheme.inkPrimary(scheme))
                    .lineLimit(1)

                Text(zone.displayBadge)
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(BrighterTheme.zoneAccent(for: zone, scheme: scheme))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)

                Text("· \(controller.nearestLevel)/\(controller.maxLevel)")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(BrighterTheme.inkSecondary(scheme))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)

                Spacer()

                // Compact circular power/blackout toggle (Lunar signature!)
                Button {
                    if zone == .off {
                        controller.setLevel(5, animated: true, showHUD: false)
                    } else {
                        controller.jumpToBlackout()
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
                .help(zone == .off ? "恢复点亮屏幕" : "物理关背光灭屏 (0 nits)")
            }

            // Centerpiece Row: Sun icon + Precision Ruler Dial + Large Airy Non-Wrapping Nits Readout
            HStack(alignment: .center, spacing: 10) {
                PlumpSunIcon(zone: zone, size: 15)
                    .padding(.top, 5)

                PrecisionRulerSlider(controller: controller, compact: false)

                // Large light-weight Hermès terracotta numeral (guaranteed 1-line, zero wrapping!)
                VStack(alignment: .trailing, spacing: 1) {
                    Text(primaryNumeral)
                        .font(.system(size: 25, weight: .regular, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(
                            zone == .off
                                ? BrighterTheme.inkSecondary(scheme)
                                : BrighterTheme.accent(scheme)
                        )
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)

                    Text(secondaryUnit)
                        .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(BrighterTheme.inkSecondary(scheme))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .frame(minWidth: 68, alignment: .trailing)
                .padding(.top, 2)
            }

            // Bottom Soft-Washed Tactile Preset Pills (Inspired by Lunar's "• True Tone" pill!)
            HStack(spacing: 6) {
                softPresetPill(
                    title: "灭屏",
                    isActive: zone == .off
                ) {
                    controller.jumpToBlackout()
                }

                softPresetPill(
                    title: "600 SDR",
                    isActive: zone == .sdrMax
                ) {
                    controller.jumpToSDRMax()
                }

                softPresetPill(
                    title: customXDR >= 1585 ? "XDR" : "\(customXDR)",
                    isActive: zone == .xdr && abs(controller.targetNits - controller.preferences.jumpXDRNits) <= 15
                ) {
                    controller.jumpToCustomXDR()
                }

                softPresetPill(
                    title: "满 XDR",
                    isActive: zone == .xdrMax
                ) {
                    controller.jumpToMaxXDR()
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .background(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(BrighterTheme.cardSurface(scheme))
                .overlay(
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .strokeBorder(BrighterTheme.hairline(scheme), lineWidth: 0.7)
                )
        )
    }

    private var primaryNumeral: String {
        if controller.targetNits <= 0.5 { return "0" }
        if controller.targetNits >= BrightnessCurve.xdrPeakNits - 15.0 { return "MAX" }
        return "\(Int(round(controller.targetNits)))"
    }

    private var secondaryUnit: String {
        if controller.targetNits <= 0.5 { return "OFF" }
        if controller.targetNits >= BrightnessCurve.xdrPeakNits - 15.0 { return "1600 peak" }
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
            .frame(height: 25)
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
            Text("检测到 \(controller.conflictingApps.joined(separator: "、")) 运行中，实测 F1/F2 前请先退出")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(BrighterTheme.inkSecondary(scheme))
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
    }
}
