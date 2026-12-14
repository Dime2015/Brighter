import AppKit
import SwiftUI

/// Dedicated Lunar-7-inspired native Settings window:
/// warm alabaster sidebar with tinted icon badges + clean grouped cards with Hermès terracotta controls.
struct BrighterSettingsView: View {
    @ObservedObject var controller: BrighterController
    @Environment(\.colorScheme) private var scheme

    enum Section: String, CaseIterable, Identifiable {
        case general = "通用与快捷键"
        case curve = "亮度曲线"

        var id: String { rawValue }

        var icon: String {
            switch self {
            case .general: return "gearshape"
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
        .frame(width: 660, height: 520)
        .background(BrighterTheme.detailCanvas(scheme))
    }

    // MARK: - Left Warm Alabaster Sidebar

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
                                .fill(
                                    active
                                        ? Color.white.opacity(0.22)
                                        : BrighterTheme.accentWash(scheme)
                                )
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
                Text("Built-in Liquid Retina XDR")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(BrighterTheme.inkSecondary(scheme))
                Text("0 – 600 SDR · 1600 Peak XDR")
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(BrighterTheme.inkSecondary(scheme).opacity(0.75))
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 14)
        }
        .padding(.horizontal, 10)
        .frame(width: 188)
        .background(BrighterTheme.sidebarSurface(scheme))
    }

    // MARK: - Right Detail Canvas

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
                    if selectedSection == .general {
                        generalSectionContent
                    } else {
                        curveSectionContent
                    }
                }
                .padding(20)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - General & Shortcuts Section

    private var generalSectionContent: some View {
        VStack(spacing: 14) {
            settingsGroup(title: "启动与悬浮提示（HUD）") {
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
                        Text("按 F1 / F2 时浮现的小窗口显示位置")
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
                        Text("辅助功能权限（F1 / F2 接管）")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(BrighterTheme.inkPrimary(scheme))
                        Text(controller.isAccessibilityGranted ? "已授权，键盘亮度键与快捷直达正常运行" : "需要授权以替换原生 16 格亮度控制")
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

            settingsGroup(title: "直达快捷键与柔性过渡") {
                VStack(alignment: .leading, spacing: 8) {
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
                        Text("\(sym)F2  600 nits SDR")
                        Text("·")
                        Text("≥600 \(sym)F2  XDR 目标")
                    }
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(BrighterTheme.inkSecondary(scheme))
                }

                groupDivider

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("XDR 快捷直达目标亮度")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(BrighterTheme.inkPrimary(scheme))
                        Spacer()
                        Text("\(Int(round(controller.preferences.jumpXDRNits))) nits")
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundStyle(BrighterTheme.accent(scheme))
                            .lineLimit(1)
                            .fixedSize()
                    }

                    Slider(value: $controller.preferences.jumpXDRNits, in: 700...1600, step: 50)
                        .tint(BrighterTheme.accent(scheme))

                    HStack(spacing: 6) {
                        ForEach([850.0, 1000.0, 1200.0, 1400.0, 1600.0], id: \.self) { preset in
                            let selected = abs(controller.preferences.jumpXDRNits - preset) < 20
                            Button {
                                controller.preferences.jumpXDRNits = preset
                            } label: {
                                Text(preset >= 1590 ? "满 XDR" : "\(Int(preset))")
                                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(selected ? BrighterTheme.accentDeep(scheme) : BrighterTheme.inkSecondary(scheme))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 4.5)
                                    .background(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .fill(selected ? BrighterTheme.accentWash(scheme) : BrighterTheme.pillSurface(scheme))
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                groupDivider

                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("柔性渐进过渡时长")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(BrighterTheme.inkPrimary(scheme))
                        Text("人眼感知空间 60fps Ease-Out 缓动，柔和不闪眼")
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
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(BrighterTheme.inkPrimary(scheme))
                        Text("初段柔和精准，按住越久丝滑提速直达 0 或满亮（升至 600 nits 带轻微磁吸停顿）")
                            .font(.system(size: 10.5))
                            .foregroundStyle(BrighterTheme.inkSecondary(scheme))
                    }
                }
                .toggleStyle(HermesToggleStyle())

                groupDivider

                Toggle(isOn: $controller.preferences.enableCommandFunctionKeys) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("同时支持 ⌘F1 / ⌘F2 调节亮度")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(BrighterTheme.inkPrimary(scheme))
                        Text("兼容已绑定 ⌘F1 / ⌘F2 的鼠标按键与滚轮（⌘⇧F1 / ⌘⇧F2 同样支持直达跳档）")
                            .font(.system(size: 10.5))
                            .foregroundStyle(BrighterTheme.inkSecondary(scheme))
                    }
                }
                .toggleStyle(HermesToggleStyle())
            }
        }
    }

    // MARK: - Curve Section

    private var curveSectionContent: some View {
        let sdrIdx = controller.sdrMaxLevel
        let maxIdx = controller.maxLevel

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
                                controller.setLevel(idx, animated: true, showHUD: false)
                            } label: {
                                Text(idx == maxIdx ? "MAX XDR" : "\(Int(stop.nits)) nits")
                                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                    .monospacedDigit()
                                    .foregroundStyle(
                                        controller.nearestLevel == idx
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

/// Warm terracotta area graph matching Lunar 7's ambient-brightness curve aesthetic.
private struct NonlinearCurveGraph: View {
    @ObservedObject var controller: BrighterController
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let maxIdx = controller.maxLevel
        let sdrIdx = controller.sdrMaxLevel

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
                let isCurrent = stop.index == controller.nearestLevel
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
                contentRect: NSRect(x: 0, y: 0, width: 660, height: 520),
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
