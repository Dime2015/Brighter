import SwiftUI

/// Lunar-7-inspired precision graduated ruler brightness dial in Hermès terracotta tones.
/// Dynamically adapts to any curve step count (10 / 14 / 18 / custom) with a crisp 600-nit SDR anchor.
struct PrecisionRulerSlider: View {
    @ObservedObject var controller: BrighterController
    var compact: Bool = false
    @Environment(\.colorScheme) private var scheme

    @State private var isDragging = false

    private var thumbDiameter: CGFloat { compact ? 14 : 18 }
    private var rulerHeight: CGFloat { compact ? 22 : 30 }

    var body: some View {
        let maxIdx = controller.maxLevel
        let sdrIdx = controller.sdrMaxLevel

        VStack(spacing: compact ? 2 : 4) {
            GeometryReader { geo in
                let pad = thumbDiameter / 2 + 2
                let usableW = max(1, geo.size.width - pad * 2)
                let progress = CGFloat(max(0, min(1, controller.continuousLevel / Double(maxIdx))))
                let sdrRatio = CGFloat(sdrIdx) / CGFloat(maxIdx)
                let thumbX = pad + usableW * progress
                let sdrX = pad + usableW * sdrRatio
                let baselineY = geo.size.height - (compact ? 4 : 5)

                ZStack(alignment: .topLeading) {
                    if !compact {
                        let badgeX = min(geo.size.width - 22, sdrX + usableW * (1.0 - sdrRatio) * 0.52)
                        xdrBadgeView
                            .position(x: badgeX, y: 6)
                    }

                    Canvas { ctx, _ in
                        let subPerStep = maxIdx <= 12 ? 3 : 2
                        let totalSubTicks = maxIdx * subPerStep
                        let activeAccent = BrighterTheme.accent(scheme)
                        let mutedTick = scheme == .dark
                            ? Color.white.opacity(0.22)
                            : Color(red: 0.45, green: 0.34, blue: 0.26).opacity(0.26)
                        let activeTick = activeAccent.opacity(scheme == .dark ? 0.85 : 0.72)

                        var baseLine = Path()
                        baseLine.move(to: CGPoint(x: pad, y: baselineY))
                        baseLine.addLine(to: CGPoint(x: pad + usableW, y: baselineY))
                        ctx.stroke(baseLine, with: .color(mutedTick.opacity(0.7)), lineWidth: 1.0)

                        if progress > 0.001 {
                            var activeLine = Path()
                            activeLine.move(to: CGPoint(x: pad, y: baselineY))
                            activeLine.addLine(to: CGPoint(x: thumbX, y: baselineY))
                            ctx.stroke(activeLine, with: .color(activeAccent), lineWidth: 1.5)
                        }

                        for i in 0...totalSubTicks {
                            let ratio = CGFloat(i) / CGFloat(totalSubTicks)
                            let x = pad + usableW * ratio
                            let isMajor = (i % subPerStep == 0)
                            let isSDRAnchor = (i == sdrIdx * subPerStep)
                            let isPastSDR = (i > sdrIdx * subPerStep)

                            let tickH: CGFloat
                            if isSDRAnchor {
                                tickH = compact ? 13 : 16
                            } else if isMajor {
                                tickH = compact ? 9.5 : 12
                            } else {
                                tickH = compact ? 4.8 : 6.0
                            }

                            let isActive = x <= thumbX + 0.5 && progress > 0.001
                            let color: Color
                            if isSDRAnchor {
                                color = activeAccent.opacity(isActive ? 1.0 : 0.75)
                            } else if isActive {
                                color = activeTick
                            } else if isPastSDR {
                                color = activeAccent.opacity(scheme == .dark ? 0.28 : 0.24)
                            } else {
                                color = mutedTick
                            }

                            var p = Path()
                            p.move(to: CGPoint(x: x, y: baselineY))
                            p.addLine(to: CGPoint(x: x, y: baselineY - tickH))
                            ctx.stroke(
                                p,
                                with: .color(color),
                                style: StrokeStyle(lineWidth: isSDRAnchor ? 1.5 : (isMajor ? 1.1 : 0.85), lineCap: .round)
                            )
                        }
                    }

                    Circle()
                        .fill(BrighterTheme.cardSurface(scheme))
                        .frame(width: thumbDiameter, height: thumbDiameter)
                        .overlay(
                            Circle()
                                .strokeBorder(
                                    controller.currentZone == .off
                                        ? BrighterTheme.inkSecondary(scheme)
                                        : BrighterTheme.accent(scheme),
                                    lineWidth: compact ? 2.2 : 2.5
                                )
                        )
                        .shadow(color: Color.black.opacity(scheme == .dark ? 0.45 : 0.16), radius: 3, x: 0, y: 1.5)
                        .scaleEffect(isDragging ? 1.08 : 1.0)
                        .animation(.spring(response: 0.20, dampingFraction: 0.75), value: isDragging)
                        .position(x: thumbX, y: baselineY - (compact ? 6 : 7.5))
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            isDragging = true
                            let ratio = max(0.0, min(1.0, (value.location.x - pad) / usableW))
                            let snapped = Int(round(ratio * Double(maxIdx)))
                            if snapped != controller.nearestLevel || abs(controller.targetContinuousLevel - Double(snapped)) > 0.15 {
                                controller.setLevel(snapped, animated: true, showHUD: false)
                            }
                        }
                        .onEnded { _ in
                            isDragging = false
                        }
                )
            }
            .frame(height: rulerHeight + (compact ? 0 : 12))

            if !compact {
                GeometryReader { geo in
                    let pad = thumbDiameter / 2 + 2
                    let usableW = max(1, geo.size.width - pad * 2)
                    let sdrX = pad + usableW * (CGFloat(sdrIdx) / CGFloat(maxIdx))

                    ZStack {
                        HStack {
                            Text("0 nits")
                                .fixedSize()
                                .foregroundStyle(controller.currentZone == .off ? BrighterTheme.blackoutRed : BrighterTheme.inkSecondary(scheme).opacity(0.75))
                            Spacer()
                            Text("MAX")
                                .fixedSize()
                                .foregroundStyle(controller.currentZone == .xdrMax ? BrighterTheme.accent(scheme) : BrighterTheme.inkSecondary(scheme).opacity(0.75))
                        }
                        .padding(.horizontal, 2)

                        Text("600 nits")
                            .fixedSize()
                            .foregroundStyle(
                                controller.currentZone == .sdrMax
                                    ? BrighterTheme.accent(scheme)
                                    : BrighterTheme.inkSecondary(scheme).opacity(0.85)
                            )
                            .position(x: sdrX, y: geo.size.height / 2)
                    }
                }
                .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                .frame(height: 11)
            }
        }
    }

    private var xdrBadgeView: some View {
        let isXDR = controller.currentZone.isXDR
        return HStack(spacing: 2.5) {
            Image(systemName: isXDR ? "sun.max.fill" : "lock.fill")
                .font(.system(size: 7, weight: .bold))
            Text("XDR")
                .font(.system(size: 7.5, weight: .bold, design: .monospaced))
        }
        .foregroundStyle(isXDR ? BrighterTheme.accentDeep(scheme) : BrighterTheme.inkSecondary(scheme).opacity(0.85))
        .padding(.horizontal, 5)
        .padding(.vertical, 1.5)
        .background(
            Capsule()
                .fill(isXDR ? BrighterTheme.accentWash(scheme) : BrighterTheme.pillSurface(scheme).opacity(0.85))
                .overlay(
                    Capsule()
                        .strokeBorder(
                            isXDR ? BrighterTheme.accent(scheme).opacity(0.35) : BrighterTheme.hairline(scheme),
                            lineWidth: 0.6
                        )
                )
        )
        .fixedSize()
    }
}
