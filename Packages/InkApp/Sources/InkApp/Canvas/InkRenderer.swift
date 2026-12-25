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

/// Papier-Muster einer Seite (A4, in Punkten).
enum PaperRenderer {
    static let spacing: CGFloat = 24

    static func draw(_ template: PaperTemplate, in ctx: CGContext, size: CGSize, dirty: CGRect) {
        ctx.setFillColor(UIColor(Esro.paper).cgColor)
        ctx.fill(dirty)
        switch template {
        case .blank:
            return
        case .lined:
            ctx.setFillColor(UIColor(Esro.indigo).withAlphaComponent(0.22).cgColor)
            var y = spacing * 3
            while y < size.height - spacing {
                if y >= dirty.minY - 1, y <= dirty.maxY + 1 {
                    ctx.fill(CGRect(x: 0, y: y, width: size.width, height: 0.6))
                }
                y += spacing
            }
        case .grid:
            ctx.setFillColor(UIColor.black.withAlphaComponent(0.1).cgColor)
            var x = spacing
            while x < size.width {
                if x >= dirty.minX - 1, x <= dirty.maxX + 1 {
                    ctx.fill(CGRect(x: x, y: dirty.minY, width: 0.5, height: dirty.height))
                }
                x += spacing
            }
            var y = spacing
            while y < size.height {
                if y >= dirty.minY - 1, y <= dirty.maxY + 1 {
                    ctx.fill(CGRect(x: dirty.minX, y: y, width: dirty.width, height: 0.5))
                }
                y += spacing
            }
        case .stars:
            ctx.setFillColor(UIColor.black.withAlphaComponent(0.25).cgColor)
            var y = spacing / 2
            while y < size.height {
                if y >= dirty.minY - 2, y <= dirty.maxY + 2 {
                    var x = spacing / 2
                    while x < size.width {
                        if x >= dirty.minX - 2, x <= dirty.maxX + 2 {
                            ctx.fillEllipse(in: CGRect(x: x - 0.9, y: y - 0.9, width: 1.8, height: 1.8))
                        }
                        x += spacing
                    }
                }
                y += spacing
            }
        }
    }
}
