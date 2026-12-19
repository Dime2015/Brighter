import AppKit
import SwiftUI

/// Interactive hotkey recorder button allowing the user to bind ANY modifier + key combo
/// (including F1–F12, letters, Space) to the 3-state Stay-Awake & Blackout shortcut.
private struct HotkeyRecorderButton: View {
    @ObservedObject var controller: BrighterController
    @Binding var binding: CustomHotkeyBinding
    @Environment(\.colorScheme) private var scheme

    @State private var isRecording = false
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: 6) {
            Button {
                if isRecording {
                    stopRecording()
                } else {
                    startRecording()
                }
            } label: {
                Text(isRecording ? "请按下组合键…" : binding.displayString)
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(isRecording ? Color.white : BrighterTheme.accentDeep(scheme))
                    .padding(.horizontal, 12)
                    .frame(height: 26)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(isRecording ? BrighterTheme.accent(scheme) : BrighterTheme.accentWash(scheme))
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .strokeBorder(BrighterTheme.accent(scheme).opacity(0.45), lineWidth: 0.8)
                            )
                    )
            }
            .buttonStyle(.plain)

            if binding != .defaultStayAwake {
                Button("默认") {
                    stopRecording()
                    binding = .defaultStayAwake
                }
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(BrighterTheme.inkSecondary(scheme))
                .buttonStyle(.plain)
            }
        }
        .onDisappear {
            stopRecording()
        }
    }

    private func startRecording() {
        isRecording = true
        controller.isRecordingShortcut = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .systemDefined]) { event in
            // Esc cancels recording
            if event.type == .keyDown && event.keyCode == 53 {
                stopRecording()
                return nil
            }

            let flags = event.modifierFlags
            let shift = flags.contains(.shift)
            let ctrl = flags.contains(.control)
            let opt = flags.contains(.option)
            let cmd = flags.contains(.command)
            guard shift || ctrl || opt || cmd else {
                return nil
            }

            if event.type == .systemDefined && event.subtype.rawValue == 8 {
                let data1 = event.data1
                let nxCode = (data1 & 0xFFFF0000) >> 16
                let keyState = ((data1 & 0x0000FFFF) & 0xFF00) >> 8
                if keyState == 0x0A {
                    if nxCode == 3 {
                        binding = CustomHotkeyBinding(keyCode: 122, useShift: shift, useControl: ctrl, useOption: opt, useCommand: cmd)
                        stopRecording()
                        return nil
                    } else if nxCode == 2 {
                        binding = CustomHotkeyBinding(keyCode: 120, useShift: shift, useControl: ctrl, useOption: opt, useCommand: cmd)
                        stopRecording()
                        return nil
                    }
                }
                return nil
            }

            if event.type == .keyDown {
                binding = CustomHotkeyBinding(
                    keyCode: Int(event.keyCode),
                    useShift: shift,
                    useControl: ctrl,
                    useOption: opt,
                    useCommand: cmd
                )
                stopRecording()
                return nil
            }
            return event
        }
    }

    private func stopRecording() {
        isRecording = false
        controller.isRecordingShortcut = false
        if let m = monitor {
            NSEvent.removeMonitor(m)
            monitor = nil
        }
    }
}

/// Dedicated Lunar-7-inspired native Settings window:
/// warm alabaster sidebar + grouped matte-clay cards for Multi-Display Routing, Stay-Awake, Shortcuts & Curves.
struct BrighterSettingsView: View {
    @ObservedObject var controller: BrighterController
    @Environment(\.colorScheme) private var scheme

    enum Section: String, CaseIterable, Identifiable {
        case general = "通用与多屏"
        case shortcuts = "快捷键与防休眠"
        case curve = "亮度曲线"

        var id: String { rawValue }

        var icon: String {
            switch self {
            case .general: return "display.2"
            case .shortcuts: return "command"
            case .curve: return "sun.max"
            }
        }
    }

    @State private var selectedSection: Section = .general

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Rectangle()
                .fill(BrighterTheme.hairline(scheme))
                .frame(width: 1)
            detailPane
        }
        .frame(width: 680, height: 540)
        .background(BrighterTheme.detailCanvas(scheme))
    }

    // MARK: - Left Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                PlumpSunIcon(zone: .sdrMax, size: 18)
                Text("Brighter")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(BrighterTheme.inkPrimary(scheme))
            }
            .padding(.horizontal, 12)
            .padding(.top, 14)
            .padding(.bottom, 10)

            ForEach(Section.allCases) { section in
                let active = selectedSection == section
                Button {
                    selectedSection = section
                } label: {
                    HStack(spacing: 9) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(active ? Color.white.opacity(0.22) : BrighterTheme.accentWash(scheme))
                                .frame(width: 22, height: 22)
                            Image(systemName: section.icon)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(active ? Color.white : BrighterTheme.accent(scheme))
                        }

                        Text(section.rawValue)
                            .font(.system(size: 12.5, weight: active ? .semibold : .medium))
                            .foregroundStyle(active ? Color.white : BrighterTheme.inkPrimary(scheme))
                            .lineLimit(1)

                        Spacer()
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(active ? BrighterTheme.accent(scheme) : Color.clear)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            Spacer()

            VStack(alignment: .leading, spacing: 3) {
                Text("CLI: brighter --help")
                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(BrighterTheme.accent(scheme).opacity(0.9))
                Text("已连接 \(controller.displays.count) 台显示器")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(BrighterTheme.inkSecondary(scheme))
                Text(controller.displays.map { $0.name }.joined(separator: " · "))
                    .font(.system(size: 9.5))
                    .foregroundStyle(BrighterTheme.inkSecondary(scheme).opacity(0.75))
                    .lineLimit(2)
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 14)
        }
        .padding(.horizontal, 10)
        .frame(width: 192)
        .background(BrighterTheme.sidebarSurface(scheme))
    }

    // MARK: - Detail Pane

    private var detailPane: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(BrighterTheme.accentWash(scheme))
                        .frame(width: 26, height: 26)
                    Image(systemName: selectedSection.icon)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(BrighterTheme.accent(scheme))
                }
                Text(selectedSection.rawValue)
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(BrighterTheme.inkPrimary(scheme))
                Spacer()
                if selectedSection == .curve {
                    Button("恢复默认曲线") {
                        controller.resetDefaultCurve()
                    }
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(BrighterTheme.accent(scheme))
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 14)

            Rectangle()
                .fill(BrighterTheme.hairline(scheme))
                .frame(height: 1)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 14) {
                    switch selectedSection {
                    case .general:
                        generalSectionContent
                    case .shortcuts:
                        shortcutsSectionContent
                    case .curve:
                        curveSectionContent
                    }
                }
                .padding(20)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Section 1: General & Multi-Display Routing

    private var generalSectionContent: some View {
        VStack(spacing: 14) {
            settingsGroup(title: "多屏控制路由") {
                VStack(alignment: .leading, spacing: 9) {
                    HStack(spacing: 5) {
                        ForEach(DisplayRoutingMode.allCases) { mode in
                            let selected = controller.preferences.routingMode == mode
                            Button {
                                controller.preferences.routingMode = mode
                                if mode == .locked && controller.preferences.lockedDisplayKey == nil {
                                    controller.preferences.lockedDisplayKey = controller.primaryDisplay?.persistentKey
                                }
                            } label: {
                                Text(mode.displayName)
                                    .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                                    .foregroundStyle(selected ? Color.white : BrighterTheme.inkPrimary(scheme))
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 28)
                                    .background(
                                        RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                                            .fill(selected ? BrighterTheme.accent(scheme) : BrighterTheme.pillSurface(scheme))
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Text(controller.preferences.routingMode.description)
                        .font(.system(size: 10.5))
                        .foregroundStyle(BrighterTheme.inkSecondary(scheme))

                    if controller.preferences.routingMode == .locked {
                        groupDivider
                        HStack {
                            Text("锁定目标屏幕")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(BrighterTheme.inkPrimary(scheme))
                            Spacer()
                            HStack(spacing: 5) {
                                ForEach(controller.displays) { d in
                                    let isLocked = controller.preferences.lockedDisplayKey == d.persistentKey
                                    Button {
                                        controller.preferences.lockedDisplayKey = d.persistentKey
                                    } label: {
                                        Text(d.name)
                                            .font(.system(size: 11, weight: isLocked ? .semibold : .medium))
                                            .foregroundStyle(isLocked ? Color.white : BrighterTheme.inkPrimary(scheme))
                                            .padding(.horizontal, 10)
                                            .frame(height: 24)
                                            .background(
                                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                    .fill(isLocked ? BrighterTheme.accent(scheme) : BrighterTheme.pillSurface(scheme))
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    groupDivider

                    // Connected displays summary list
                    VStack(spacing: 6) {
                        ForEach(controller.displays) { d in
                            HStack(spacing: 8) {
                                Image(systemName: d.isBuiltIn ? "laptopcomputer" : "display")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(BrighterTheme.accent(scheme))
                                    .frame(width: 16)
                                Text(d.name)
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(BrighterTheme.inkPrimary(scheme))
                                Text(d.backend.badgeText)
                                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(BrighterTheme.accentDeep(scheme))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(BrighterTheme.accentWash(scheme)))
                                Spacer()
                                Text(d.knowsExactNits ? "\(Int(round(d.targetNits))) nits" : "\(d.targetSDRPercent)%")
                                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                                    .foregroundStyle(BrighterTheme.inkSecondary(scheme))
                            }
                        }
                    }
                }
            }

            settingsGroup(title: "启动、HUD 与权限") {
                Toggle(isOn: Binding(
                    get: { controller.launchAtLogin },
                    set: { controller.setLaunchAtLogin($0) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("开机自动启动")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(BrighterTheme.inkPrimary(scheme))
                        Text("登录 macOS 后自动在菜单栏后台运行 Brighter")
                            .font(.system(size: 10.5))
                            .foregroundStyle(BrighterTheme.inkSecondary(scheme))
                    }
                }
                .toggleStyle(HermesToggleStyle())

                groupDivider

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("亮度 HUD 浮窗位置")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(BrighterTheme.inkPrimary(scheme))
                        Text("在当前被调屏幕的顶部或底部显示液态玻璃胶囊")
                            .font(.system(size: 10.5))
                            .foregroundStyle(BrighterTheme.inkSecondary(scheme))
                    }
                    Spacer()
                    HStack(spacing: 3) {
                        ForEach(HUDPosition.allCases) { pos in
                            let selected = controller.preferences.hudPosition == pos
                            Button {
                                controller.preferences.hudPosition = pos
                            } label: {
                                Text(pos.displayName)
                                    .font(.system(size: 11, weight: selected ? .semibold : .medium))
                                    .foregroundStyle(selected ? Color.white : BrighterTheme.inkPrimary(scheme))
                                    .padding(.horizontal, 10)
                                    .frame(height: 24)
                                    .background(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .fill(selected ? BrighterTheme.accent(scheme) : BrighterTheme.pillSurface(scheme))
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                groupDivider

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("辅助功能权限（接管亮度键与快捷键）")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(BrighterTheme.inkPrimary(scheme))
                        Text(controller.isAccessibilityGranted ? "已授权，键盘/鼠标亮度键与防休眠快捷键正常运行" : "需要授权以接管 F1/F2 与全局快捷键")
                            .font(.system(size: 10.5))
                            .foregroundStyle(BrighterTheme.inkSecondary(scheme))
                    }
                    Spacer()
                    if controller.isAccessibilityGranted {
                        Text("已授权")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(BrighterTheme.accentDeep(scheme))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(BrighterTheme.accentWash(scheme)))
                            .fixedSize()
                    } else {
                        Button("前往系统设置") {
                            controller.refreshAccessibilityAndStartTap(promptIfNeeded: true)
                            controller.openAccessibilitySettings()
                        }
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(BrighterTheme.accent(scheme)))
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // MARK: - Section 2: Stay-Awake & Shortcuts

    private var shortcutsSectionContent: some View {
        VStack(spacing: 14) {
            settingsGroup(title: "离桌防休眠 & 息屏（Vibe Coding 三态循环）") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("三态循环快捷键")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(BrighterTheme.inkPrimary(scheme))
                            Text("第 1 下微光防休眠 · 第 2 下全黑息屏防休眠 · 第 3 下恢复（按 F1/F2 也会自动解除）")
                                .font(.system(size: 10.5))
                                .foregroundStyle(BrighterTheme.inkSecondary(scheme))
                        }
                        Spacer()
                        HotkeyRecorderButton(
                            controller: controller,
                            binding: $controller.preferences.stayAwakeHotkey
                        )
                    }

                    groupDivider

                    HStack {
                        Text("防休眠保持时长")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(BrighterTheme.inkPrimary(scheme))
                        Spacer()
                        HStack(spacing: 4) {
                            ForEach([30, 60, 120, 240, 0], id: \.self) { mins in
                                let selected = controller.preferences.stayAwakeDurationMinutes == mins
                                Button {
                                    controller.preferences.stayAwakeDurationMinutes = mins
                                } label: {
                                    Text(mins == 0 ? "常开" : (mins >= 60 ? "\(mins / 60)h" : "\(mins)m"))
                                        .font(.system(size: 10.5, weight: selected ? .semibold : .medium, design: .monospaced))
                                        .foregroundStyle(selected ? Color.white : BrighterTheme.inkPrimary(scheme))
                                        .padding(.horizontal, 9)
                                        .frame(height: 23)
                                        .background(
                                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                .fill(selected ? BrighterTheme.accent(scheme) : BrighterTheme.pillSurface(scheme))
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }

            settingsGroup(title: "亮度直达、长按加速与鼠标键") {
                VStack(alignment: .leading, spacing: 10) {
                    Text("快捷直达修饰键")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(BrighterTheme.inkPrimary(scheme))

                    HStack(spacing: 4) {
                        ForEach(JumpShortcutModifier.allCases) { mod in
                            let selected = controller.preferences.jumpModifier == mod
                            Button {
                                controller.preferences.jumpModifier = mod
                            } label: {
                                Text(mod.displayName)
                                    .font(.system(size: 11, weight: selected ? .semibold : .medium, design: .monospaced))
                                    .foregroundStyle(selected ? Color.white : BrighterTheme.inkPrimary(scheme))
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 26)
                                    .background(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .fill(selected ? BrighterTheme.accent(scheme) : BrighterTheme.pillSurface(scheme))
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    let sym = controller.preferences.jumpModifier.symbol
                    HStack(spacing: 12) {
                        Text("\(sym)F1  全黑灭屏")
                        Text("·")
                        Text("\(sym)F2  600 nits / 100%")
                        Text("·")
                        Text("≥600 \(sym)F2  XDR 目标")
                    }
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(BrighterTheme.inkSecondary(scheme))

                    groupDivider

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("XDR 快捷直达目标亮度")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(BrighterTheme.inkPrimary(scheme))
                            Spacer()
                            Text("\(Int(round(controller.preferences.jumpXDRNits))) nits")
                                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(BrighterTheme.accent(scheme))
                                .fixedSize()
                        }
                        Slider(value: $controller.preferences.jumpXDRNits, in: 700...1600, step: 50)
                            .tint(BrighterTheme.accent(scheme))
                    }

                    groupDivider

                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("柔性渐进过渡时长")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(BrighterTheme.inkPrimary(scheme))
                            Text("60fps 人眼感知空间 Ease-Out 缓动")
                                .font(.system(size: 10.5))
                                .foregroundStyle(BrighterTheme.inkSecondary(scheme))
                        }
                        Spacer()
                        Slider(value: $controller.preferences.transitionDurationMs, in: 100...420, step: 20)
                            .frame(width: 110)
                            .tint(BrighterTheme.accent(scheme))
                        Text("\(Int(controller.preferences.transitionDurationMs)) ms")
                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(BrighterTheme.accent(scheme))
                            .frame(width: 52, alignment: .trailing)
                            .fixedSize()
                    }

                    groupDivider

                    Toggle(isOn: $controller.preferences.holdAcceleration) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("长按 F1 / F2 渐进加速")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(BrighterTheme.inkPrimary(scheme))
                            Text("初段柔和，按住越久丝滑提速（内置屏 600 nits 带轻微磁吸停顿）")
                                .font(.system(size: 10.5))
                                .foregroundStyle(BrighterTheme.inkSecondary(scheme))
                        }
                    }
                    .toggleStyle(HermesToggleStyle())

                    groupDivider

                    Toggle(isOn: $controller.preferences.enableCommandFunctionKeys) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("同时支持 ⌘F1 / ⌘F2 调节亮度")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(BrighterTheme.inkPrimary(scheme))
                            Text("兼容已绑定 ⌘F1 / ⌘F2 的鼠标按键与滚轮")
                                .font(.system(size: 10.5))
                                .foregroundStyle(BrighterTheme.inkSecondary(scheme))
                        }
                    }
                    .toggleStyle(HermesToggleStyle())
                }
            }
        }
    }

    // MARK: - Section 3: Curve

    private var curveSectionContent: some View {
        let sdrIdx = controller.sdrMaxLevel
        let maxIdx = controller.maxLevel
        let primary = controller.primaryDisplay

        return VStack(spacing: 14) {
            settingsGroup(title: "步长密度预设") {
                HStack(spacing: 6) {
                    ForEach(CurvePreset.allCases) { preset in
                        let selected = controller.preferences.preset == preset
                        Button {
                            controller.applyPreset(preset)
                        } label: {
                            VStack(spacing: 2) {
                                Text(preset.displayName)
                                    .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                                Text(preset.subtitle)
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .opacity(0.8)
                            }
                            .foregroundStyle(selected ? Color.white : BrighterTheme.inkPrimary(scheme))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(selected ? BrighterTheme.accent(scheme) : BrighterTheme.pillSurface(scheme))
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            settingsGroup(title: "非线性人眼感知曲线") {
                NonlinearCurveGraph(controller: controller)
                    .frame(height: 88)
            }

            settingsGroup(title: "逐档等效亮度微调（0 / \(sdrIdx) / \(maxIdx) 档为硬件锚点）") {
                VStack(spacing: 7) {
                    ForEach(controller.preferences.curve.stops) { stop in
                        let idx = stop.index
                        let isLocked = controller.preferences.curve.isLockedAnchor(idx)
                        let currentIdx = primary.map { controller.nearestLevel(for: $0) } ?? -1

                        HStack(spacing: 10) {
                            Text(String(format: "%02d", idx))
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundStyle(idx == sdrIdx ? BrighterTheme.accent(scheme) : BrighterTheme.inkSecondary(scheme))
                                .frame(width: 22, alignment: .leading)

                            Text(stop.label)
                                .font(.system(size: 11.5, weight: idx == sdrIdx ? .semibold : .regular))
                                .foregroundStyle(idx == sdrIdx ? BrighterTheme.accent(scheme) : BrighterTheme.inkPrimary(scheme))
                                .frame(width: 68, alignment: .leading)

                            if isLocked {
                                Text(idx == sdrIdx ? "原生 SDR 100% 精准边界" : (idx == 0 ? "物理关背光" : "硬件峰值上限"))
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(BrighterTheme.inkSecondary(scheme))
                                Spacer()
                            } else {
                                let margin: Double = idx < sdrIdx ? 2 : 30
                                let minBound = controller.preferences.curve.stops[idx - 1].nits + margin
                                let maxBound = controller.preferences.curve.stops[idx + 1].nits - margin
                                Slider(
                                    value: Binding(
                                        get: { controller.preferences.curve.stops[idx].nits },
                                        set: { controller.updateStopNits(index: idx, nits: $0) }
                                    ),
                                    in: minBound...max(minBound + 1, maxBound),
                                    step: idx < sdrIdx ? 2 : 20
                                )
                                .tint(BrighterTheme.accent(scheme))
                            }

                            Button {
                                controller.setLevel(idx, for: primary?.displayID, animated: true, showHUD: false)
                            } label: {
                                Text(idx == maxIdx ? "MAX XDR" : "\(Int(stop.nits)) nits")
                                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                    .monospacedDigit()
                                    .foregroundStyle(
                                        currentIdx == idx
                                            ? BrighterTheme.accent(scheme)
                                            : BrighterTheme.inkPrimary(scheme).opacity(0.85)
                                    )
                                    .frame(width: 68, alignment: .trailing)
                                    .lineLimit(1)
                                    .fixedSize()
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private func settingsGroup<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            Text(title)
                .font(.system(size: 12.5, weight: .bold, design: .rounded))
                .foregroundStyle(BrighterTheme.inkPrimary(scheme))
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(BrighterTheme.groupedCard(scheme))
        )
    }

    private var groupDivider: some View {
        Rectangle()
            .fill(BrighterTheme.hairline(scheme))
            .frame(height: 0.7)
    }
}

private struct NonlinearCurveGraph: View {
    @ObservedObject var controller: BrighterController
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let maxIdx = controller.maxLevel
        let sdrIdx = controller.sdrMaxLevel
        let currentIdx = controller.primaryDisplay.map { controller.nearestLevel(for: $0) } ?? -1

        Canvas { ctx, size in
            let padX: CGFloat = 12
            let padY: CGFloat = 12
            let w = size.width - padX * 2
            let h = size.height - padY * 2
            let stops = controller.preferences.curve.stops
            let accent = BrighterTheme.accent(scheme)

            func pt(level: Double, nits: Double) -> CGPoint {
                CGPoint(
                    x: padX + CGFloat(level / Double(maxIdx)) * w,
                    y: padY + (1.0 - CGFloat(nits / BrightnessCurve.xdrPeakNits)) * h
                )
            }

            let sdrY = pt(level: Double(sdrIdx), nits: 600).y
            var refLine = Path()
            refLine.move(to: CGPoint(x: padX, y: sdrY))
            refLine.addLine(to: CGPoint(x: padX + w, y: sdrY))
            ctx.stroke(refLine, with: .color(accent.opacity(0.32)), style: StrokeStyle(lineWidth: 0.8, dash: [3, 3]))

            var line = Path()
            var area = Path()
            for (i, stop) in stops.enumerated() {
                let p = pt(level: Double(stop.index), nits: stop.nits)
                if i == 0 {
                    line.move(to: p)
                    area.move(to: CGPoint(x: p.x, y: padY + h))
                    area.addLine(to: p)
                } else {
                    line.addLine(to: p)
                    area.addLine(to: p)
                }
            }
            area.addLine(to: CGPoint(x: padX + w, y: padY + h))
            area.closeSubpath()

            ctx.fill(
                area,
                with: .linearGradient(
                    Gradient(colors: [accent.opacity(0.24), accent.opacity(0.03)]),
                    startPoint: CGPoint(x: 0, y: padY),
                    endPoint: CGPoint(x: 0, y: padY + h)
                )
            )
            ctx.stroke(line, with: .color(accent), style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))

            for stop in stops {
                let p = pt(level: Double(stop.index), nits: stop.nits)
                let isCurrent = stop.index == currentIdx
                let r: CGFloat = isCurrent ? 3.8 : (stop.index == sdrIdx ? 2.8 : 1.7)
                let rect = CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)
                ctx.fill(Path(ellipseIn: rect), with: .color(isCurrent ? BrighterTheme.cardSurface(scheme) : accent))
                if isCurrent {
                    ctx.stroke(Path(ellipseIn: rect), with: .color(accent), lineWidth: 1.8)
                }
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(BrighterTheme.cardSurface(scheme))
        )
    }
}

/// Manages the singleton Settings window.
@MainActor
final class BrighterSettingsWindowController {
    private var window: NSWindow?
    private let controller: BrighterController

    init(controller: BrighterController) {
        self.controller = controller
    }

    func show() {
        if window == nil {
            let win = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 680, height: 540),
                styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            win.title = "Brighter 设置"
            win.titlebarAppearsTransparent = true
            win.titleVisibility = .hidden
            win.isReleasedWhenClosed = false
            win.center()
            win.contentView = NSHostingView(rootView: BrighterSettingsView(controller: controller))
            self.window = win
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
