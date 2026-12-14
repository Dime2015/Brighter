import AppKit
import SwiftUI

/// Unified understated Matte Terracotta Clay (窑变粘土橙) + warm linen/smoked-espresso palette
/// shared across Popover, Precision Ruler, Settings Window, Menu Bar icon, and Liquid Glass HUD.
enum BrighterTheme {
    /// Core matte terracotta clay tokens (exact match to HUD clay palette).
    static let clayLight = Color(red: 0.755, green: 0.485, blue: 0.365)   // #C17C5D — soft dusty clay
    static let clayMid   = Color(red: 0.655, green: 0.395, blue: 0.285)   // #A76549 — matte kiln clay
    static let clayDeep  = Color(red: 0.565, green: 0.325, blue: 0.230)   // #90533B — deep raw sienna clay
    static let claySand  = Color(red: 0.835, green: 0.625, blue: 0.525)   // #D59F86 — calm warm clay-sand

    /// Primary matte clay accent (`#9E5D43` light / `#C17C5D` dark).
    static func accent(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? clayLight
            : Color(red: 0.620, green: 0.365, blue: 0.263)
    }

    /// Deeper/softer clay tone for active pill text & fine contrast.
    static func accentDeep(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? claySand
            : Color(red: 0.502, green: 0.286, blue: 0.200)
    }

    /// Soft dusty clay wash for active pills, sidebar badges & XDR indicators.
    static func accentWash(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? clayLight.opacity(0.20)
            : clayMid.opacity(0.14)
    }

    /// Muted earthy rose-clay for OFF / Blackout power button so it harmonizes with matte clay.
    static let blackoutRed = Color(red: 0.720, green: 0.305, blue: 0.315)

    /// Outer popover warm shell (warm linen stone in Light, smoked obsidian-umber in Dark).
    static func outerSurface(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.125, green: 0.110, blue: 0.102)
            : Color(red: 0.935, green: 0.918, blue: 0.896)
    }

    /// Inner elevated card (warm paper ivory in Light, warm dark espresso in Dark).
    static func cardSurface(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.172, green: 0.152, blue: 0.140)
            : Color(red: 0.985, green: 0.976, blue: 0.965)
    }

    /// Settings sidebar warm alabaster surface.
    static func sidebarSurface(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.135, green: 0.120, blue: 0.112)
            : Color(red: 0.962, green: 0.949, blue: 0.933)
    }

    /// Settings detail canvas surface.
    static func detailCanvas(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.110, green: 0.098, blue: 0.092)
            : Color(red: 0.996, green: 0.992, blue: 0.987)
    }

    /// Soft grouped card inside Settings detail view.
    static func groupedCard(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.165, green: 0.146, blue: 0.136)
            : Color(red: 0.952, green: 0.941, blue: 0.927)
    }

    /// Pill button inactive surface.
    static func pillSurface(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color.white.opacity(0.075)
            : Color(red: 0.885, green: 0.865, blue: 0.840).opacity(0.68)
    }

    /// Warm hairline border.
    static func hairline(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color.white.opacity(0.09)
            : Color(red: 0.45, green: 0.36, blue: 0.28).opacity(0.12)
    }

    /// Primary ink.
    static func inkPrimary(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.955, green: 0.935, blue: 0.915)
            : Color(red: 0.165, green: 0.140, blue: 0.125)
    }

    /// Secondary muted warm stone ink.
    static func inkSecondary(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.650, green: 0.605, blue: 0.568)
            : Color(red: 0.510, green: 0.465, blue: 0.430)
    }

    static func zoneAccent(for zone: BrightnessZone, scheme: ColorScheme) -> Color {
        switch zone {
        case .off: return inkSecondary(scheme)
        case .sdr, .sdrMax, .xdr, .xdrMax: return accent(scheme)
        }
    }
}

/// Custom Hermès-terracotta pill toggle matching Lunar 7's refined switch style.
struct HermesToggleStyle: ToggleStyle {
    @Environment(\.colorScheme) private var scheme

    func makeBody(configuration: Configuration) -> some View {
        HStack {
            configuration.label
            Spacer()
            Button {
                withAnimation(.spring(response: 0.22, dampingFraction: 0.78)) {
                    configuration.isOn.toggle()
                }
            } label: {
                ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                    Capsule()
                        .fill(
                            configuration.isOn
                                ? BrighterTheme.accent(scheme)
                                : (scheme == .dark ? Color.white.opacity(0.15) : Color.black.opacity(0.13))
                        )
                        .frame(width: 34, height: 19)

                    Circle()
                        .fill(Color.white)
                        .frame(width: 15, height: 15)
                        .shadow(color: Color.black.opacity(0.16), radius: 1.5, x: 0, y: 0.8)
                        .padding(2)
                }
            }
            .buttonStyle(.plain)
        }
    }
}

/// Frameless, perfectly symmetrical 1/3 rising sun arc emblem echoing Brighter's App Icon.
/// Used across Popover, Settings, and Liquid Glass HUD (zero box or border frame).
struct PlumpSunIcon: View {
    var zone: BrightnessZone
    var size: CGFloat = 16
    var monochromeColor: Color? = nil
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Canvas { ctx, canvasSize in
            let unit = min(canvasSize.width, canvasSize.height)
            let midX = canvasSize.width / 2
            let baseY = canvasSize.height * 0.78
            let spanHalf = unit * 0.44
            // Symmetrical 1/3 circular dome rising cleanly from baseY
            let domeHeight = unit * 0.34
            let r = (spanHalf * spanHalf + domeHeight * domeHeight) / (2.0 * domeHeight)
            let centerY = baseY + (r - domeHeight)
            let sunCenter = CGPoint(x: midX, y: centerY)
            let startAngle = Angle(radians: Double(atan2(baseY - centerY, -spanHalf)))
            let endAngle = Angle(radians: Double(atan2(baseY - centerY, spanHalf)))

            let primaryColor: Color = monochromeColor ?? (zone == .off ? BrighterTheme.inkSecondary(scheme) : BrighterTheme.accent(scheme))

            var dome = Path()
            dome.addArc(center: sunCenter, radius: r, startAngle: startAngle, endAngle: endAngle, clockwise: false)
            dome.closeSubpath()

            if zone == .off {
                // Quiet frameless eclipsed horizon arc + crisp thin base
                var arcOnly = Path()
                arcOnly.addArc(center: sunCenter, radius: r, startAngle: startAngle, endAngle: endAngle, clockwise: false)
                ctx.stroke(
                    arcOnly,
                    with: .color(primaryColor.opacity(0.68)),
                    style: StrokeStyle(lineWidth: max(1.15, unit * 0.085), lineCap: .round)
                )
                var baseLine = Path()
                baseLine.move(to: CGPoint(x: midX - spanHalf, y: baseY))
                baseLine.addLine(to: CGPoint(x: midX + spanHalf, y: baseY))
                ctx.stroke(
                    baseLine,
                    with: .color(primaryColor.opacity(0.45)),
                    style: StrokeStyle(lineWidth: max(0.9, unit * 0.06), lineCap: .round)
                )
            } else {
                // Delicate symmetrical atmospheric corona arc hovering cleanly above the dome
                let coronaR = r + unit * 0.145
                let coronaInset = 0.08
                var corona = Path()
                corona.addArc(
                    center: sunCenter,
                    radius: coronaR,
                    startAngle: Angle(radians: startAngle.radians + coronaInset),
                    endAngle: Angle(radians: endAngle.radians - coronaInset),
                    clockwise: false
                )
                ctx.stroke(
                    corona,
                    with: .color(primaryColor.opacity(zone.isXDR ? 0.50 : 0.34)),
                    style: StrokeStyle(lineWidth: max(0.85, unit * 0.06), lineCap: .round)
                )

                // Sculpted 1/3 dome fill with subtle radial limb-brightening depth
                ctx.fill(
                    dome,
                    with: .radialGradient(
                        Gradient(stops: [
                            .init(color: primaryColor.opacity(0.72), location: 0.45),
                            .init(color: primaryColor.opacity(0.95), location: 0.90),
                            .init(color: primaryColor, location: 1.0)
                        ]),
                        center: sunCenter,
                        startRadius: 0,
                        endRadius: r
                    )
                )

                // Crisp luminous upper crest stroke
                var crest = Path()
                crest.addArc(center: sunCenter, radius: r, startAngle: startAngle, endAngle: endAngle, clockwise: false)
                ctx.stroke(
                    crest,
                    with: .color(primaryColor),
                    style: StrokeStyle(lineWidth: max(0.75, unit * 0.055), lineCap: .round)
                )
            }
        }
        .frame(width: size, height: size)
    }
}

/// Renders a frameless, perfectly symmetrical 1/3 rising sun arc for the macOS menu bar (`18x18 pt` @2x Retina).
/// Zero box or square border — just a pure sculpted solar horizon with delicate concentric corona glow:
/// - OFF: quiet hollow symmetrical horizon arc (adaptive monochrome template)
/// - SDR: pure frameless symmetrical 1/3 dome with radial limb shading & delicate corona arc (adaptive template)
/// - XDR: matte kiln terracotta clay 1/3 dome with luminous clay-sand crest & soft dusty-clay corona arc
enum MenuBarSunIconRenderer {
    static func render(for zone: BrightnessZone) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.setAllowsAntialiasing(true)
            ctx.setShouldAntialias(true)

            // Note: NSImage(flipped: false) has origin (0,0) at bottom-left, Y increases upward.
            let midX = rect.midX
            let baseY: CGFloat = 5.4
            let spanHalf: CGFloat = 6.7      // Clean breathing room so outer corona never clips 18x18 edges
            let domeHeight: CGFloat = 5.0    // Graceful, poised 1/3 symmetrical rising solar arc
            let r = (spanHalf * spanHalf + domeHeight * domeHeight) / (2.0 * domeHeight)
            let centerY = baseY - (r - domeHeight)
            let sunCenter = CGPoint(x: midX, y: centerY)

            // Angles in standard Y-up coordinates: right intersection -> top -> left intersection
            let rightAngle = atan2(baseY - centerY, spanHalf)
            let leftAngle = atan2(baseY - centerY, -spanHalf)

            let horizonClip = CGRect(x: 0, y: baseY, width: rect.width, height: rect.height - baseY)

            let domePath = CGMutablePath()
            domePath.addArc(center: sunCenter, radius: r, startAngle: rightAngle, endAngle: leftAngle, clockwise: false)
            domePath.closeSubpath()

            let crestPath = CGMutablePath()
            crestPath.addArc(center: sunCenter, radius: r, startAngle: rightAngle, endAngle: leftAngle, clockwise: false)

            let coronaR = r + 2.25
            let coronaTrim: CGFloat = 0.22
            let coronaPath = CGMutablePath()
            coronaPath.addArc(
                center: sunCenter,
                radius: coronaR,
                startAngle: rightAngle + coronaTrim,
                endAngle: leftAngle - coronaTrim,
                clockwise: false
            )

            let colorSpace = CGColorSpaceCreateDeviceRGB()

            if zone.isXDR {
                // Soft warm dusty-clay atmospheric halo clipped cleanly above horizon
                ctx.saveGState()
                ctx.clip(to: horizonClip)
                let glowColors = [
                    CGColor(red: 0.86, green: 0.65, blue: 0.54, alpha: 0.34),
                    CGColor(red: 0.72, green: 0.45, blue: 0.34, alpha: 0.08),
                    CGColor(red: 0.72, green: 0.45, blue: 0.34, alpha: 0.0)
                ] as CFArray
                if let glow = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 0.5, 1.0]) {
                    ctx.drawRadialGradient(glow, startCenter: sunCenter, startRadius: r, endCenter: sunCenter, endRadius: r + 3.6, options: [])
                }

                // Delicate floating concentric warm clay-sand corona arc
                ctx.setStrokeColor(CGColor(red: 0.87, green: 0.67, blue: 0.57, alpha: 0.68))
                ctx.setLineWidth(0.9)
                ctx.setLineCap(.round)
                ctx.addPath(coronaPath)
                ctx.strokePath()

                // Frameless symmetrical 1/3 matte terracotta clay solar dome
                ctx.saveGState()
                ctx.addPath(domePath)
                ctx.clip()
                let sunColors = [
                    CGColor(red: 0.50, green: 0.27, blue: 0.18, alpha: 1.0), // Deep burnt sienna base
                    CGColor(red: 0.70, green: 0.43, blue: 0.31, alpha: 1.0), // Matte terracotta clay
                    CGColor(red: 0.89, green: 0.70, blue: 0.60, alpha: 1.0)  // Luminous solar crest
                ] as CFArray
                if let sunGrad = CGGradient(colorsSpace: colorSpace, colors: sunColors, locations: [0.30, 0.78, 1.0]) {
                    ctx.drawRadialGradient(sunGrad, startCenter: sunCenter, startRadius: 0, endCenter: sunCenter, endRadius: r, options: [.drawsBeforeStartLocation])
                }
                ctx.restoreGState()

                // Razor-crisp luminous crest edge (clipped above horizon for dead-flat base)
                ctx.setStrokeColor(CGColor(red: 0.94, green: 0.79, blue: 0.71, alpha: 0.92))
                ctx.setLineWidth(0.85)
                ctx.setLineCap(.butt)
                ctx.addPath(crestPath)
                ctx.strokePath()
                ctx.restoreGState()
                return true
            }

            // Adaptive monochrome template (OFF & SDR)
            let ink = NSColor.labelColor
            ctx.saveGState()
            ctx.clip(to: horizonClip)
            if zone == .off {
                ctx.setStrokeColor(ink.withAlphaComponent(0.60).cgColor)
                ctx.setLineWidth(1.2)
                ctx.setLineCap(.butt)
                ctx.addPath(crestPath)
                ctx.strokePath()

                ctx.setStrokeColor(ink.withAlphaComponent(0.42).cgColor)
                ctx.setLineWidth(1.0)
                ctx.move(to: CGPoint(x: midX - spanHalf, y: baseY + 0.5))
                ctx.addLine(to: CGPoint(x: midX + spanHalf, y: baseY + 0.5))
                ctx.strokePath()
            } else {
                // Delicate floating symmetrical concentric atmospheric corona arc
                ctx.setStrokeColor(ink.withAlphaComponent(0.40).cgColor)
                ctx.setLineWidth(0.9)
                ctx.setLineCap(.round)
                ctx.addPath(coronaPath)
                ctx.strokePath()

                // Pure frameless 1/3 rising sun dome with subtle radial limb-brightening depth
                ctx.saveGState()
                ctx.addPath(domePath)
                ctx.clip()
                let monoColors = [
                    ink.withAlphaComponent(0.64).cgColor,
                    ink.withAlphaComponent(0.88).cgColor,
                    ink.withAlphaComponent(1.00).cgColor
                ] as CFArray
                if let grad = CGGradient(colorsSpace: colorSpace, colors: monoColors, locations: [0.30, 0.78, 1.0]) {
                    ctx.drawRadialGradient(grad, startCenter: sunCenter, startRadius: 0, endCenter: sunCenter, endRadius: r, options: [.drawsBeforeStartLocation])
                }
                ctx.restoreGState()

                // Crisp bright crest rim
                ctx.setStrokeColor(ink.withAlphaComponent(1.0).cgColor)
                ctx.setLineWidth(0.85)
                ctx.setLineCap(.butt)
                ctx.addPath(crestPath)
                ctx.strokePath()
            }
            ctx.restoreGState()
            return true
        }
        image.isTemplate = !zone.isXDR
        return image
    }
}
