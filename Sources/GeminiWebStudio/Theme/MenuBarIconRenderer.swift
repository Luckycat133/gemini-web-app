import AppKit
import CoreGraphics
import GeminiWebCoreKit

@MainActor
enum MenuBarIconRenderer {
    private static var cache: [MenuBarIconState: NSImage] = [:]

    static func image(for state: MenuBarIconState) -> NSImage {
        if let cached = cache[state] { return cached }
        let rendered = render(state: state)
        cache[state] = rendered
        return rendered
    }

    private static func render(state: MenuBarIconState) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            guard let cg = NSGraphicsContext.current?.cgContext else { return false }
            cg.setAllowsAntialiasing(true)
            cg.setShouldAntialias(true)
            cg.setLineCap(.round)
            cg.setLineJoin(.round)
            cg.setFillColor(NSColor.black.cgColor)
            cg.setStrokeColor(NSColor.black.cgColor)

            func fillStar(_ center: CGPoint, _ radius: CGFloat, _ lineWidth: CGFloat) {
                cg.setLineWidth(lineWidth)
                cg.addPath(sparklePath(center: center, radius: radius))
                cg.drawPath(using: .fillStroke)
            }

            switch state {
            case .onlineIdle:
                fillStar(CGPoint(x: 9.0, y: 9.0), 6.7, 0.75)
            case .onlineBusy:
                fillStar(CGPoint(x: 7.9, y: 8.2), 5.9, 0.7)
                fillStar(CGPoint(x: 14.3, y: 13.9), 2.7, 0.45)
            case .degraded:
                fillStar(CGPoint(x: 8.3, y: 8.5), 6.2, 0.7)
                cg.saveGState()
                cg.setBlendMode(.clear)
                cg.fillEllipse(in: CGRect(x: 10.8, y: 10.6, width: 6.6, height: 6.6))
                cg.restoreGState()
                cg.fillEllipse(in: CGRect(x: 12.0, y: 11.8, width: 4.2, height: 4.2))
            case .offline:
                cg.setLineWidth(1.35)
                cg.addPath(sparklePath(center: CGPoint(x: 9.0, y: 9.0), radius: 6.2))
                cg.strokePath()
                cg.saveGState()
                cg.setBlendMode(.clear)
                cg.setLineWidth(3.1)
                cg.move(to: CGPoint(x: 3.1, y: 3.1)); cg.addLine(to: CGPoint(x: 14.9, y: 14.9)); cg.strokePath()
                cg.restoreGState()
                cg.setLineWidth(1.45)
                cg.move(to: CGPoint(x: 3.2, y: 3.2)); cg.addLine(to: CGPoint(x: 14.8, y: 14.8)); cg.strokePath()
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    private nonisolated static func sparklePath(center: CGPoint, radius r: CGFloat) -> CGPath {
        let (cx, cy, c1, c2) = (center.x, center.y, r * 0.34, r * 0.11)
        let p = CGMutablePath()
        p.move(to: CGPoint(x: cx, y: cy + r))
        p.addCurve(to: CGPoint(x: cx + r, y: cy), control1: CGPoint(x: cx + c2, y: cy + c1), control2: CGPoint(x: cx + c1, y: cy + c2))
        p.addCurve(to: CGPoint(x: cx, y: cy - r), control1: CGPoint(x: cx + c1, y: cy - c2), control2: CGPoint(x: cx + c2, y: cy - c1))
        p.addCurve(to: CGPoint(x: cx - r, y: cy), control1: CGPoint(x: cx - c2, y: cy - c1), control2: CGPoint(x: cx - c1, y: cy - c2))
        p.addCurve(to: CGPoint(x: cx, y: cy + r), control1: CGPoint(x: cx - c1, y: cy + c2), control2: CGPoint(x: cx - c2, y: cy + c1))
        p.closeSubpath()
        return p
    }
}
