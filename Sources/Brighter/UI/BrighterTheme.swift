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

/// Sculptural full-bleed 1/3 solar limb emblem echoing Brighter's hyper-realistic App Icon.
/// Used across Popover, Settings, and Liquid Glass HUD.
struct PlumpSunIcon: View {
    var zone: BrightnessZone
    var size: CGFloat = 16
    var monochromeColor: Color? = nil
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Canvas { ctx, canvasSize in
            let unit = min(canvasSize.width, canvasSize.height)
            let frameRect = CGRect(
                x: (canvasSize.width - unit) / 2 + unit * 0.06,
                y: (canvasSize.height - unit) / 2 + unit * 0.06,
                width: unit * 0.88,
                height: unit * 0.88
            )
            let cornerR = frameRect.width * 0.27
            let aperture = Path(roundedRect: frameRect, cornerRadius: cornerR)

            let primaryColor: Color = monochromeColor ?? (zone == .off ? BrighterTheme.inkSecondary(scheme) : BrighterTheme.accent(scheme))

            // Draw inside clipped rounded-square aperture
            ctx.drawLayer { layer in
                layer.clip(to: aperture)

                // Asymmetric 1/3 rising solar circle bleeding off the lower-left / bottom edges
                let sunRadius = frameRect.width * 0.82
                let sunCenter = CGPoint(
                    x: frameRect.minX + frameRect.width * 0.28,
                    y: frameRect.maxY + sunRadius * 0.50
                )
                let sunRect = CGRect(
                    x: sunCenter.x - sunRadius,
                    y: sunCenter.y - sunRadius,
                    width: sunRadius * 2,
                    height: sunRadius * 2
                )
                let sunPath = Path(ellipseIn: sunRect)

                if zone == .off {
                    // Hollow eclipsed horizon arc
                    layer.stroke(
                        sunPath,
                        with: .color(primaryColor.opacity(0.65)),
                        style: StrokeStyle(lineWidth: max(1.0, unit * 0.08))
                    )
                } else {
                    // Delicate concentric atmospheric corona arc above the solar limb
                    let coronaR = sunRadius + frameRect.width * 0.14
                    let coronaRect = CGRect(
                        x: sunCenter.x - coronaR,
                        y: sunCenter.y - coronaR,
                        width: coronaR * 2,
                        height: coronaR * 2
                    )
                    layer.stroke(
                        Path(ellipseIn: coronaRect),
                        with: .color(primaryColor.opacity(0.32)),
                        style: StrokeStyle(lineWidth: max(0.75, unit * 0.055))
                    )

                    // Sculptural limb-gradient solar body (brighter glowing crest, deeper textured body)
                    layer.fill(
                        sunPath,
                        with: .radialGradient(
                            Gradient(stops: [
                                .init(color: primaryColor.opacity(0.74), location: 0.45),
                                .init(color: primaryColor.opacity(0.95), location: 0.92),
                                .init(color: primaryColor, location: 1.0)
                            ]),
                            center: sunCenter,
                            startRadius: 0,
                            endRadius: sunRadius
                        )
                    )

                    // Razor-crisp bright limb crest rim
                    layer.stroke(
                        sunPath,
                        with: .color(primaryColor),
                        style: StrokeStyle(lineWidth: max(0.8, unit * 0.06))
                    )
                }
            }

            // Crisp architectural aperture border
            ctx.stroke(
                aperture,
                with: .color(primaryColor.opacity(zone == .off ? 0.55 : 0.85)),
                style: StrokeStyle(lineWidth: max(1.0, unit * 0.075))
            )
        }
        .frame(width: size, height: size)
    }
}

/// Renders a miniature full-bleed 1/3 rising solar limb icon for the macOS menu bar (`18x18 pt` @2x Retina).
/// - OFF: quiet hollow hairline aperture + eclipsed horizon arc (adaptive monochrome template)
/// - SDR: sculpted adaptive monochrome template with radial limb shading & delicate concentric corona arc
/// - XDR: living miniature of the App Icon — smoked obsidian sky + luminous matte terracotta clay 1/3 solar limb
enum MenuBarSunIconRenderer {
    static func render(for zone: BrightnessZone) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.setAllowsAntialiasing(true)
            ctx.setShouldAntialias(true)

            let box = rect.insetBy(dx: 1.5, dy: 1.5) // 15x15 pt crisp optical square
            let cornerR: CGFloat = 4.0
            let aperturePath = CGPath(roundedRect: box, cornerWidth: cornerR, cornerHeight: cornerR, transform: nil)

            // Asymmetric 1/3 solar limb geometry (Note: NSImage flipped:false has origin at bottom-left!)
            let sunRadius: CGFloat = 12.2
            let sunCenter = CGPoint(
                x: box.minX + box.width * 0.28,
                y: box.minY - sunRadius * 0.48
            )
            let sunRect = CGRect(
                x: sunCenter.x - sunRadius,
                y: sunCenter.y - sunRadius,
                width: sunRadius * 2,
                height: sunRadius * 2
            )

            let colorSpace = CGColorSpaceCreateDeviceRGB()

            if zone.isXDR {
                // Full-color Matte Terracotta Clay miniature echoing the hyper-realistic App Icon!
                ctx.saveGState()
                ctx.addPath(aperturePath)
                ctx.clip()

                // Deep velvety smoked obsidian backdrop
                ctx.setFillColor(CGColor(red: 0.095, green: 0.080, blue: 0.072, alpha: 0.94))
                ctx.fill(box)

                // Soft warm dusty-clay atmospheric corona glow bleeding into space
                let glowColors = [
                    CGColor(red: 0.84, green: 0.61, blue: 0.49, alpha: 0.42),
                    CGColor(red: 0.68, green: 0.41, blue: 0.30, alpha: 0.14),
                    CGColor(red: 0.10, green: 0.08, blue: 0.07, alpha: 0.0)
                ] as CFArray
                if let glowGrad = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 0.45, 1.0]) {
                    ctx.drawRadialGradient(
                        glowGrad,
                        startCenter: sunCenter,
                        startRadius: sunRadius,
                        endCenter: sunCenter,
                        endRadius: sunRadius + 4.8,
                        options: []
                    )
                }

                // 1/3 Kiln Terracotta Clay solar body with radial limb-brightening depth
                ctx.saveGState()
                ctx.addEllipse(in: sunRect)
                ctx.clip()

                let sunColors = [
                    CGColor(red: 0.50, green: 0.27, blue: 0.18, alpha: 1.0), // Deep burnt clay core
                    CGColor(red: 0.69, green: 0.42, blue: 0.30, alpha: 1.0), // Mid matte terracotta
                    CGColor(red: 0.87, green: 0.67, blue: 0.56, alpha: 1.0)  // Luminous solar crest
                ] as CFArray
                if let sunGrad = CGGradient(colorsSpace: colorSpace, colors: sunColors, locations: [0.35, 0.82, 1.0]) {
                    ctx.drawRadialGradient(
                        sunGrad,
                        startCenter: sunCenter,
                        startRadius: 0,
                        endCenter: sunCenter,
                        endRadius: sunRadius,
                        options: [.drawsBeforeStartLocation]
                    )
                }

                // Subtle internal micro-texture contour arc for tactile realism
                let innerTexR = sunRadius - 2.1
                let innerTexRect = CGRect(x: sunCenter.x - innerTexR, y: sunCenter.y - innerTexR, width: innerTexR * 2, height: innerTexR * 2)
                ctx.setStrokeColor(CGColor(red: 0.38, green: 0.19, blue: 0.12, alpha: 0.28))
                ctx.setLineWidth(0.7)
                ctx.strokeEllipse(in: innerTexRect)
                ctx.restoreGState()

                // Razor-fine luminous crest line along the solar limb
                ctx.setStrokeColor(CGColor(red: 0.94, green: 0.78, blue: 0.69, alpha: 0.85))
                ctx.setLineWidth(0.85)
                ctx.strokeEllipse(in: sunRect)
                ctx.restoreGState()

                // Subtle anodized warm clay-obsidian frame border
                ctx.setStrokeColor(CGColor(red: 0.84, green: 0.63, blue: 0.52, alpha: 0.52))
                ctx.setLineWidth(0.95)
                ctx.addPath(aperturePath)
                ctx.strokePath()
                return true
            }

            // Monochrome adaptive template (OFF & SDR)
            let ink = NSColor.labelColor
            ctx.saveGState()
            ctx.addPath(aperturePath)
            ctx.clip()

            if zone == .off {
                // Hollow hairline horizon arc (sun set / blackout)
                ctx.setStrokeColor(ink.withAlphaComponent(0.55).cgColor)
                ctx.setLineWidth(1.05)
                ctx.strokeEllipse(in: sunRect)
            } else {
                // Delicate concentric atmospheric corona arc floating above the solar limb
                let coronaR = sunRadius + 2.0
                let coronaRect = CGRect(
                    x: sunCenter.x - coronaR,
                    y: sunCenter.y - coronaR,
                    width: coronaR * 2,
                    height: coronaR * 2
                )
                ctx.setStrokeColor(ink.withAlphaComponent(0.30).cgColor)
                ctx.setLineWidth(0.75)
                ctx.strokeEllipse(in: coronaRect)

                // Sculpted 1/3 solar limb with subtle radial limb-brightening depth
                ctx.saveGState()
                ctx.addEllipse(in: sunRect)
                ctx.clip()

                let monoColors = [
                    ink.withAlphaComponent(0.62).cgColor,
                    ink.withAlphaComponent(0.86).cgColor,
                    ink.withAlphaComponent(1.00).cgColor
                ] as CFArray
                if let monoGrad = CGGradient(colorsSpace: colorSpace, colors: monoColors, locations: [0.35, 0.82, 1.0]) {
                    ctx.drawRadialGradient(
                        monoGrad,
                        startCenter: sunCenter,
                        startRadius: 0,
                        endCenter: sunCenter,
                        endRadius: sunRadius,
                        options: [.drawsBeforeStartLocation]
                    )
                }

                // Subtle internal concentric solar grain contour for fine visual texture on Retina
                let innerR = sunRadius - 2.2
                let innerRect = CGRect(x: sunCenter.x - innerR, y: sunCenter.y - innerR, width: innerR * 2, height: innerR * 2)
                ctx.setStrokeColor(ink.withAlphaComponent(0.22).cgColor)
                ctx.setLineWidth(0.65)
                ctx.strokeEllipse(in: innerRect)
                ctx.restoreGState()

                // Crisp bright crest rim
                ctx.setStrokeColor(ink.withAlphaComponent(1.0).cgColor)
                ctx.setLineWidth(0.95)
                ctx.strokeEllipse(in: sunRect)
            }
            ctx.restoreGState()

            // Crisp architectural rounded-square aperture border
            ctx.setStrokeColor(ink.withAlphaComponent(zone == .off ? 0.52 : 0.88).cgColor)
            ctx.setLineWidth(1.1)
            ctx.addPath(aperturePath)
            ctx.strokePath()
            return true
        }
        image.isTemplate = !zone.isXDR
        return image
    }
}
