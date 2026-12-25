import InkCore
import SwiftUI
import UIKit

/// Zeichnet Striche (aus InkCore) mit Core Graphics.
enum InkRenderer {
    /// Umriss eines Strichs als weicher Pfad.
    static func path(for stroke: Stroke) -> CGPath {
        smoothPath(StrokeGeometry.outline(for: stroke))
    }

    /// Polygon mit runden Ecken: von Kantenmitte zu Kantenmitte,
    /// die Ecken dienen als Kontrollpunkte.
    static func smoothPath(_ points: [InkPoint]) -> CGPath {
        let path = CGMutablePath()
        guard points.count > 2 else { return path }
        func cg(_ p: InkPoint) -> CGPoint { CGPoint(x: p.x, y: p.y) }
        let start = cg(points[0].lerp(to: points[1], 0.5))
        path.move(to: start)
        for i in 1..<points.count {
            let corner = points[i]
            let next = points[(i + 1) % points.count]
            path.addQuadCurve(to: cg(corner.lerp(to: next, 0.5)), control: cg(corner))
        }
        path.addQuadCurve(to: start, control: cg(points[0]))
        path.closeSubpath()
        return path
    }

    static func fill(_ path: CGPath, stroke: Stroke, in ctx: CGContext) {
        let style = stroke.pen.style
        ctx.saveGState()
        if style.multiplies { ctx.setBlendMode(.multiply) }
        ctx.setFillColor(cgColor(stroke.color, opacity: style.opacity))
        ctx.addPath(path)
        ctx.fillPath()
        ctx.restoreGState()
    }

    static func cgColor(_ color: InkColor, opacity: Double = 1) -> CGColor {
        CGColor(srgbRed: color.red, green: color.green, blue: color.blue, alpha: color.alpha * opacity)
    }
}

extension InkColor {
    var swiftUIColor: Color {
        Color(.sRGB, red: red, green: green, blue: blue, opacity: alpha)
    }
}

/// Papier einer Seite – im Stil klassischer Collegeblöcke:
/// Kopfzeile oben, roter Heftrand links, 8-mm-Lineatur bzw. 5-mm-Raster,
/// Ränder in Millimetern (damit der Ausdruck wie ein echtes Blatt aussieht).
enum PaperRenderer {
    static func draw(_ spec: PaperSpec, in ctx: CGContext, size: CGSize, dirty: CGRect) {
        let mm = PenSettings.pointsPerMillimeter
        let margins = spec.margins
        let dark = spec.color.isDark
        let paper = InkColor(rgba: spec.color.rgba)

        ctx.setFillColor(InkRenderer.cgColor(paper))
        ctx.fill(dirty)

        let line = dark
            ? UIColor(white: 1, alpha: 0.14).cgColor
            : UIColor(red: 0.47, green: 0.66, blue: 0.86, alpha: 0.55).cgColor
        let margin = UIColor(red: 0.89, green: 0.45, blue: 0.52, alpha: dark ? 0.5 : 0.75).cgColor
        let dot = dark ? UIColor(white: 1, alpha: 0.28).cgColor : UIColor(white: 0.15, alpha: 0.28).cgColor
        let spacing = spec.pattern.spacingMillimeters * mm
        let top = margins.top
        let bottom = size.height - margins.bottom

        func horizontal(_ y: CGFloat, width: CGFloat, color: CGColor, from x0: CGFloat = 0, to x1: CGFloat? = nil) {
            guard y >= dirty.minY - 2, y <= dirty.maxY + 2 else { return }
            ctx.setFillColor(color)
            ctx.fill(CGRect(x: x0, y: y - width / 2, width: (x1 ?? size.width) - x0, height: width))
        }
        func vertical(_ x: CGFloat, width: CGFloat, color: CGColor, from y0: CGFloat, to y1: CGFloat) {
            guard x >= dirty.minX - 2, x <= dirty.maxX + 2 else { return }
            ctx.setFillColor(color)
            ctx.fill(CGRect(x: x - width / 2, y: y0, width: width, height: y1 - y0))
        }

        switch spec.pattern {
        case .blank:
            return

        case .lined:
            horizontal(top, width: 0.9, color: line) // Kopfzeile
            var y = top + spacing
            while y <= bottom {
                horizontal(y, width: 0.55, color: line)
                y += spacing
            }
            vertical(margins.left, width: 0.8, color: margin, from: 0, to: size.height)

        case .grid:
            var y = top
            while y <= bottom {
                horizontal(y, width: 0.4, color: line)
                y += spacing
            }
            // Am Heftrand ausgerichtet, nach links und rechts fortgesetzt
            var x = margins.left
            while x > 0 { x -= spacing }
            x += spacing
            while x < size.width {
                vertical(x, width: 0.4, color: line, from: top, to: y - spacing)
                x += spacing
            }
            vertical(margins.left, width: 0.8, color: margin, from: 0, to: size.height)

        case .dotted:
            let inset = 8 * mm
            ctx.setFillColor(dot)
            var y = top
            while y <= bottom {
                if y >= dirty.minY - 2, y <= dirty.maxY + 2 {
                    var x = inset
                    while x <= size.width - inset {
                        if x >= dirty.minX - 2, x <= dirty.maxX + 2 {
                            ctx.fillEllipse(in: CGRect(x: x - 0.8, y: y - 0.8, width: 1.6, height: 1.6))
                        }
                        x += spacing
                    }
                }
                y += spacing
            }
        }
    }
}
