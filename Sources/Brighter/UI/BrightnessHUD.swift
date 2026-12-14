import AppKit
import SwiftUI

/// Dark smoked liquid-glass vibrancy backdrop for the top floating OSD capsule,
/// inspired by Lunar 7's macOS Tahoe glass pill (always crisp over both light and dark windows).
private struct DarkLiquidGlassBackdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.appearance = NSAppearance(named: .darkAqua)
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.appearance = NSAppearance(named: .darkAqua)
    }
}

/// Lunar-7-inspired full-capsule Liquid Glass floating OSD HUD:
/// - Smoked dark translucent glass pill with specular glass rim
/// - Crisp circular white sun emblem on the left (Hermès terracotta sun when XDR is active)
/// - Clean two-row right stack:
///   - Top row: "Built-in" (or shortcut badge) on left, exact nits ("600 nits" / "1280 nits") on right
///   - Bottom row: slender segmented capsule bar (pure white for 0..600 SDR, subtle 600-nit notch,
///     Hermès burnt terracotta for XDR boost) + bold inline readout ("OFF" / "60%" / "100%" / "XDR" / "MAX")
struct BrightnessHUDView: View {
    @ObservedObject var controller: BrighterController

    /// Unified matte terracotta clay tokens shared with the entire Brighter UI.
    private let clayLight = BrighterTheme.clayLight
    private let clayMid   = BrighterTheme.clayMid
    private let clayDeep  = BrighterTheme.clayDeep
    private let clayText  = BrighterTheme.claySand

    var body: some View {
        let zone = controller.currentZone
        let isXDR = zone.isXDR
        let maxIdx = controller.maxLevel
        let sdrIdx = controller.sdrMaxLevel

        HStack(spacing: 13) {
            // Iconic circular white badge with crisp plump sun cutout (matte clay sun in XDR)
            ZStack {
                Circle()
                    .fill(Color.white.opacity(zone == .off ? 0.24 : 0.94))
                    .frame(width: 30, height: 30)

                PlumpSunIcon(
                    zone: zone,
                    size: 18,
                    monochromeColor: zone == .off
                        ? Color.white.opacity(0.85)
                        : (isXDR ? clayDeep : Color(red: 0.16, green: 0.16, blue: 0.17))
                )
            }
            .shadow(
                color: isXDR ? clayMid.opacity(0.32) : Color.black.opacity(0.18),
                radius: isXDR ? 4 : 2,
                x: 0,
                y: 1
            )

            VStack(alignment: .leading, spacing: 6.5) {
                // Top metadata row
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if let tag = controller.hudActionTag {
                        Text(tag)
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(isXDR ? clayText : Color.white.opacity(0.92))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    } else {
                        Text("Built-in")
                            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color.white.opacity(0.76))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)

                        if zone == .sdrMax {
                            Text("SDR 100%")
                                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(Color.white.opacity(0.55))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                    }

                    Spacer(minLength: 8)

                    Text(topRightNitsLabel)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(isXDR ? clayText.opacity(0.92) : Color.white.opacity(0.68))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }

                // Bottom row: slender segmented micro-pill bar + bold inline status/percentage
                HStack(spacing: 11) {
                    HStack(spacing: 2.2) {
                        ForEach(1...maxIdx, id: \.self) { segment in
                            let fill = segmentFill(for: segment)
                            let isXDRSegment = segment > sdrIdx

                            // Subtle vertical gap & micro divider marking exact 600-nit SDR boundary
                            if segment == sdrIdx + 1 {
                                Capsule()
                                    .fill(
                                        controller.targetContinuousLevel >= Double(sdrIdx) - 0.05
                                            ? clayText.opacity(0.75)
                                            : Color.white.opacity(0.28)
                                    )
                                    .frame(width: 1.3, height: 8.5)
                                    .padding(.horizontal, 1.4)
                            }

                            GeometryReader { segGeo in
                                ZStack(alignment: .leading) {
                                    Capsule()
                                        .fill(
                                            isXDRSegment
                                                ? clayLight.opacity(0.22)
                                                : Color.white.opacity(0.22)
                                        )

                                    if fill > 0.01 {
                                        Capsule()
                                            .fill(
                                                isXDRSegment
                                                    ? AnyShapeStyle(
                                                        LinearGradient(
                                                            colors: [clayMid, clayLight],
                                                            startPoint: .leading,
                                                            endPoint: .trailing
                                                        )
                                                    )
                                                    : AnyShapeStyle(Color.white.opacity(0.95))
                                            )
                                            .frame(width: max(2.0, segGeo.size.width * fill))
                                    }
                                }
                            }
                            .frame(height: 4.5)
                        }
                    }

                    Text(bottomRightValueLabel)
                        .font(.system(size: 13.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(
                            zone == .off
                                ? Color.white.opacity(0.55)
                                : (isXDR ? clayText : Color.white.opacity(0.96))
                        )
                        .frame(minWidth: 40, alignment: .trailing)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 18)
        .frame(width: 334, height: 56)
        .background(
            ZStack {
                DarkLiquidGlassBackdrop()
                // Smoked warm-graphite glass depth tint
                Color(red: 0.13, green: 0.125, blue: 0.122).opacity(0.46)
                // Delicate top specular liquid-glass sheen
                LinearGradient(
                    colors: [
                        Color.white.opacity(0.14),
                        Color.white.opacity(0.02),
                        Color.clear
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        )
        .clipShape(Capsule())
        .overlay(
            Capsule()
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            isXDR ? clayLight.opacity(0.38) : Color.white.opacity(0.30),
                            Color.white.opacity(0.10),
                            Color.white.opacity(0.06)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.85
                )
        )
        .shadow(color: Color.black.opacity(0.34), radius: 16, x: 0, y: 7)
    }

    private var topRightNitsLabel: String {
        if controller.displayedNits <= 0.5 && controller.targetNits <= 0.5 {
            return "0 nits"
        }
        if controller.targetNits >= BrightnessCurve.xdrPeakNits - 15.0 && controller.displayedNits >= BrightnessCurve.xdrPeakNits - 25.0 {
            return "1600 nits"
        }
        return "\(Int(round(controller.displayedNits))) nits"
    }

    private var bottomRightValueLabel: String {
        let zone = controller.currentZone
        if zone == .off && controller.displayedNits <= 1.0 {
            return "OFF"
        }
        if zone == .xdrMax && controller.displayedNits >= BrightnessCurve.xdrPeakNits - 30.0 {
            return "MAX"
        }
        if controller.displayedNits > BrightnessCurve.sdrMaxNits + 12.0 {
            return "XDR"
        }
        // Perceptual SDR percentage (0% ... 100% where 100% = exact 600 nits native SDR)
        let pct = Int(round(BrightnessCurve.perceptualCoordinate(forNits: min(BrightnessCurve.sdrMaxNits, controller.displayedNits)) * 100.0))
        return "\(max(0, min(100, pct)))%"
    }

    private func segmentFill(for segment: Int) -> CGFloat {
        let level = controller.continuousLevel
        let delta = level - Double(segment - 1)
        return CGFloat(max(0.0, min(1.0, delta)))
    }
}

/// Manages the floating non-activating Liquid Glass OSD capsule over the built-in display.
@MainActor
final class BrightnessHUDController {
    private var panel: NSPanel?
    private var hideTask: Task<Void, Never>?
    private let controller: BrighterController

    init(controller: BrighterController) {
        self.controller = controller
    }

    func show() {
        guard let screen = DisplayServicesBridge.shared.builtInScreen() ?? NSScreen.main else { return }

        if panel == nil {
            createPanel()
        }
        guard let panel else { return }

        let hudSize = NSSize(width: 374, height: 96)
        let x = screen.frame.origin.x + (screen.frame.width - hudSize.width) / 2.0
        let targetY: CGFloat
        switch controller.preferences.hudPosition {
        case .top:
            // Floats cleanly right beneath the macOS menu bar / notch
            targetY = screen.visibleFrame.maxY - hudSize.height + 6.0
        case .bottom:
            targetY = screen.frame.origin.y + 84.0
        }

        hideTask?.cancel()
        if !panel.isVisible || panel.alphaValue < 0.99 {
            let startOffsetY: CGFloat = controller.preferences.hudPosition == .top ? 6.0 : -6.0
            panel.setFrame(NSRect(origin: NSPoint(x: x, y: targetY + startOffsetY), size: hudSize), display: true)
            panel.alphaValue = panel.isVisible ? panel.alphaValue : 0.0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.14
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().alphaValue = 1.0
                panel.animator().setFrame(NSRect(origin: NSPoint(x: x, y: targetY), size: hudSize), display: true)
            }
        } else {
            panel.setFrame(NSRect(origin: NSPoint(x: x, y: targetY), size: hudSize), display: true)
        }

        hideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(1150))
            guard !Task.isCancelled, let self, let panel = self.panel else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.26
                ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
                panel.animator().alphaValue = 0.0
            }, completionHandler: {
                Task { @MainActor in
                    if panel.alphaValue <= 0.02 {
                        panel.orderOut(nil)
                    }
                }
            })
        }
    }

    private func createPanel() {
        let hudPanel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 374, height: 96),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        hudPanel.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()) - 1)
        hudPanel.collectionBehavior = [
            .canJoinAllSpaces,
            .stationary,
            .ignoresCycle,
            .fullScreenAuxiliary
        ]
        hudPanel.isOpaque = false
        hudPanel.backgroundColor = .clear
        hudPanel.hasShadow = false
        hudPanel.ignoresMouseEvents = true
        hudPanel.hidesOnDeactivate = false
        hudPanel.isReleasedWhenClosed = false

        let hosting = NSHostingView(
            rootView: BrightnessHUDView(controller: controller)
                .padding(20)
                .background(Color.clear)
        )
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        hudPanel.contentView = hosting
        self.panel = hudPanel
    }
}
