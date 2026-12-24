import AppKit
import AviatorCore

/// A small drawing kit over Core Graphics with the same calls the Rust version made on its
/// egui painter, so the Hi-Res view and the overlays port line for line. Coordinates are in
/// window points with y down (the context must be flipped).
struct Painter {
    let ctx: CGContext

    enum Align { case leftTop, centerTop, centerCenter }

    static func color(_ r: Int, _ g: Int, _ b: Int, _ a: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: a)
    }

    static func color(_ c: RGB) -> CGColor { color(Palette.r(c), Palette.g(c), Palette.b(c)) }

    /// egui's `from_rgba_premultiplied`.
    static func premultiplied(_ r: Int, _ g: Int, _ b: Int, _ a: Int) -> CGColor {
        let k = CGFloat(a) / 255
        return CGColor(srgbRed: CGFloat(r) / 255 / k, green: CGFloat(g) / 255 / k, blue: CGFloat(b) / 255 / k, alpha: k)
    }

    static let white = color(255, 255, 255)
    static let black = color(0, 0, 0)

    func rectFilled(_ r: CGRect, _ c: CGColor, radius: CGFloat = 0) {
        ctx.setFillColor(c)
        if radius > 0 {
            ctx.addPath(CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil))
            ctx.fillPath()
        } else {
            ctx.fill(r)
        }
    }

    /// A stroke drawn inside the rectangle (egui's StrokeKind::Inside).
    func rectStroke(_ r: CGRect, _ width: CGFloat, _ c: CGColor, radius: CGFloat = 0) {
        let inset = r.insetBy(dx: width / 2, dy: width / 2)
        ctx.setStrokeColor(c)
        ctx.setLineWidth(width)
        if radius > 0 {
            ctx.addPath(CGPath(roundedRect: inset, cornerWidth: max(radius - width / 2, 0), cornerHeight: max(radius - width / 2, 0), transform: nil))
            ctx.strokePath()
        } else {
            ctx.stroke(inset)
        }
    }

    func line(_ a: CGPoint, _ b: CGPoint, _ width: CGFloat, _ c: CGColor) {
        ctx.setStrokeColor(c)
        ctx.setLineWidth(width)
        ctx.setLineCap(.butt)
        ctx.beginPath()
        ctx.move(to: a)
        ctx.addLine(to: b)
        ctx.strokePath()
    }

    func circleFilled(_ c: CGPoint, _ r: CGFloat, _ col: CGColor) {
        ctx.setFillColor(col)
        ctx.fillEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
    }

    func circleStroke(_ c: CGPoint, _ r: CGFloat, _ width: CGFloat, _ col: CGColor) {
        ctx.setStrokeColor(col)
        ctx.setLineWidth(width)
        ctx.strokeEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
    }

    private static var fontCache: [Int: NSFont] = [:]

    /// Menlo Bold, as the Rust version loaded, at a size in points.
    static func mono(_ size: CGFloat) -> NSFont {
        let key = Int((size * 8).rounded())
        if let f = fontCache[key] { return f }
        let f = NSFont(name: "Menlo-Bold", size: size) ?? NSFont.monospacedSystemFont(ofSize: size, weight: .bold)
        fontCache[key] = f
        return f
    }

    private static var regularCache: [Int: NSFont] = [:]

    /// Menlo Regular, for the function key strip (as Manic Miner and Sentinel draw it).
    static func monoRegular(_ size: CGFloat) -> NSFont {
        let key = Int((size * 8).rounded())
        if let f = regularCache[key] { return f }
        let f = NSFont(name: "Menlo-Regular", size: size) ?? NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
        regularCache[key] = f
        return f
    }

    /// Draws text and returns the rectangle it took.
    @discardableResult
    func text(_ p: CGPoint, _ align: Align, _ s: String, _ size: CGFloat, _ c: CGColor, regular: Bool = false) -> CGRect {
        guard size > 0.5, !s.isEmpty else { return CGRect(origin: p, size: .zero) }
        let font = regular ? Painter.monoRegular(size) : Painter.mono(size)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor(cgColor: c) ?? .white]
        let str = NSAttributedString(string: s, attributes: attrs)
        let sz = str.size()
        let origin: CGPoint
        switch align {
        case .leftTop: origin = p
        case .centerTop: origin = CGPoint(x: p.x - sz.width / 2, y: p.y)
        case .centerCenter: origin = CGPoint(x: p.x - sz.width / 2, y: p.y - sz.height / 2)
        }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        str.draw(at: origin)
        NSGraphicsContext.restoreGraphicsState()
        return CGRect(origin: origin, size: sz)
    }

    /// Draws an image into a rectangle without smoothing (the BBC screen), the right way up in
    /// a flipped context.
    func image(_ img: CGImage, in r: CGRect, smooth: Bool = false) {
        ctx.saveGState()
        ctx.interpolationQuality = smooth ? .high : .none
        ctx.translateBy(x: r.minX, y: r.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(img, in: CGRect(origin: .zero, size: r.size))
        ctx.restoreGState()
    }
}
