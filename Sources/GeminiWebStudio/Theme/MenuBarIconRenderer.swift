import AppKit
import CoreGraphics
import GeminiWebCoreKit

/// Renders optically balanced 18×18pt Retina-crisp macOS menu bar template icons (`isTemplate = true`)
/// modeled on Google's sculpted 4-point Gemini sparkle geometry.
@MainActor
enum MenuBarIconRenderer {
    private static var cache: [MenuBarIconState: NSImage] = [:]

    static func image(for state: MenuBarIconState) -> NSImage {
        if let cached = cache[state] {
            return cached
        }
        let rendered = render(state: state)
        cache[state] = rendered
        return rendered
    }

    private static func render(state: MenuBarIconState) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { _ in
            guard let cg = NSGraphicsContext.current?.cgContext else { return false }
            cg.setAllowsAntialiasing(true)
            cg.setShouldAntialias(true)
            cg.setLineCap(.round)
            cg.setLineJoin(.round)

            switch state {
            case .onlineIdle:
                let path = sparklePath(center: CGPoint(x: 9.0, y: 9.0), radius: 6.7)
                cg.setFillColor(NSColor.black.cgColor)
                cg.setStrokeColor(NSColor.black.cgColor)
                cg.setLineWidth(0.75)
                cg.addPath(path)
                cg.drawPath(using: .fillStroke)

            case .onlineBusy:
                let mainStar = sparklePath(center: CGPoint(x: 7.9, y: 8.2), radius: 5.9)
                cg.setFillColor(NSColor.black.cgColor)
                cg.setStrokeColor(NSColor.black.cgColor)
                cg.setLineWidth(0.7)
                cg.addPath(mainStar)
                cg.drawPath(using: .fillStroke)

                let miniStar = sparklePath(center: CGPoint(x: 14.3, y: 13.9), radius: 2.7)
                cg.setLineWidth(0.45)
                cg.addPath(miniStar)
                cg.drawPath(using: .fillStroke)

            case .degraded:
                let star = sparklePath(center: CGPoint(x: 8.3, y: 8.5), radius: 6.2)
                cg.setFillColor(NSColor.black.cgColor)
                cg.setStrokeColor(NSColor.black.cgColor)
                cg.setLineWidth(0.7)
                cg.addPath(star)
                cg.drawPath(using: .fillStroke)

                // Negative-space halo cutout + crisp status dot at upper-right
                let dotCenter = CGPoint(x: 14.1, y: 13.9)
                cg.saveGState()
                cg.setBlendMode(.clear)
                cg.fillEllipse(in: CGRect(x: dotCenter.x - 3.3, y: dotCenter.y - 3.3, width: 6.6, height: 6.6))
                cg.restoreGState()

                cg.setFillColor(NSColor.black.cgColor)
                cg.fillEllipse(in: CGRect(x: dotCenter.x - 2.1, y: dotCenter.y - 2.1, width: 4.2, height: 4.2))

            case .offline:
                // Hollow Gemini sparkle with crisp negative-space diagonal slash
                let star = sparklePath(center: CGPoint(x: 9.0, y: 9.0), radius: 6.2)
                cg.setStrokeColor(NSColor.black.cgColor)
                cg.setLineWidth(1.35)
                cg.addPath(star)
                cg.strokePath()

                // Cut clean channel before drawing diagonal slash
                cg.saveGState()
                cg.setBlendMode(.clear)
                cg.setLineWidth(3.1)
                cg.move(to: CGPoint(x: 3.1, y: 3.1))
                cg.addLine(to: CGPoint(x: 14.9, y: 14.9))
                cg.strokePath()
                cg.restoreGState()

                cg.setStrokeColor(NSColor.black.cgColor)
                cg.setLineWidth(1.45)
                cg.move(to: CGPoint(x: 3.2, y: 3.2))
                cg.addLine(to: CGPoint(x: 14.8, y: 14.8))
                cg.strokePath()
            }

            return true
        }
        image.isTemplate = true
        return image
    }

    private static func sparklePath(center: CGPoint, radius r: CGFloat) -> CGPath {
        let cx = center.x
        let cy = center.y
        let c1 = r * 0.34
        let c2 = r * 0.11

        let p = CGMutablePath()
        p.move(to: CGPoint(x: cx, y: cy + r))
        p.addCurve(
            to: CGPoint(x: cx + r, y: cy),
            control1: CGPoint(x: cx + c2, y: cy + c1),
            control2: CGPoint(x: cx + c1, y: cy + c2)
        )
        p.addCurve(
            to: CGPoint(x: cx, y: cy - r),
            control1: CGPoint(x: cx + c1, y: cy - c2),
            control2: CGPoint(x: cx + c2, y: cy - c1)
        )
        p.addCurve(
            to: CGPoint(x: cx - r, y: cy),
            control1: CGPoint(x: cx - c2, y: cy - c1),
            control2: CGPoint(x: cx - c1, y: cy - c2)
        )
        p.addCurve(
            to: CGPoint(x: cx, y: cy + r),
            control1: CGPoint(x: cx - c1, y: cy + c2),
            control2: CGPoint(x: cx - c2, y: cy + c1)
        )
        p.closeSubpath()
        return p
    }
}
