import Foundation

/// Renders a note's `preview.svg`: a vector picture of the page that any Markdown viewer can show
/// without the app. Output is deterministic (same document, same bytes) so the committed fixture
/// in docs/fixtures/ can pin it.
///
/// Strokes are drawn as round-capped polylines at `base_width_pt`; variable-width outlines are a
/// possible later refinement, not part of the format.
public enum SVGRenderer {
    static let pageColor = "#ffffff"
    static let paperLineColor = "#d9d9de"
    static let paperLineWidth = 1.0
    static let paperDotColor = "#c7c7cc"
    static let paperDotRadius = 1.5
    static let textColor = "#1c1c1e"
    static let fontFamily = "-apple-system, Helvetica, Arial, sans-serif"
    static let defaultFontSize = 17.0
    static let lineHeight = 1.3
    /// Space kept below the lowest ink or text so the preview does not crop it.
    static let bottomMargin = 40.0
    static let minimumHeight = 200.0
    /// Paper spacing below this is treated as damaged and not drawn, so a bad file cannot explode the SVG.
    static let minimumPaperSpacing = 4.0

    public static func render(_ doc: StrokeDocument, includePaper: Bool) -> String {
        let width = doc.paper.canvasWidthPt
        let height = contentHeight(doc)
        let w = number(width), h = number(height)

        var out: [String] = []
        out.append("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(w)\" height=\"\(h)\" viewBox=\"0 0 \(w) \(h)\">")
        out.append("<rect x=\"0\" y=\"0\" width=\"\(w)\" height=\"\(h)\" fill=\"\(pageColor)\"/>")
        if includePaper { out += paper(doc.paper, width: width, height: height) }
        for stroke in doc.strokes {
            if let path = path(stroke) { out.append(path) }
        }
        for box in doc.textBoxes { out.append(text(box)) }
        out.append("</svg>")
        return out.joined(separator: "\n") + "\n"
    }

    // MARK: Layout

    /// max(saved page height, lowest ink or text + margin, minimum height).
    static func contentHeight(_ doc: StrokeDocument) -> Double {
        var lowest = -Double.infinity
        for stroke in doc.strokes {
            let transform = affine(stroke.transform)
            for point in stroke.points where point.count >= 2 {
                lowest = max(lowest, apply(transform, point).y)
            }
        }
        for box in doc.textBoxes { lowest = max(lowest, box.maxY) }
        var height = minimumHeight
        if doc.paper.canvasHeightPt.isFinite { height = max(height, doc.paper.canvasHeightPt) }
        if lowest.isFinite { height = max(height, lowest + bottomMargin) }
        return height
    }

    // MARK: Paper

    /// Lines and dots start one spacing from the top and left edges, like the writing canvas.
    private static func paper(_ config: PaperConfig, width: Double, height: Double) -> [String] {
        let spacing = config.lineSpacingPt
        guard config.style != .blank, spacing.isFinite, spacing >= minimumPaperSpacing else { return [] }
        let rows = steps(spacing, below: height)
        let columns = steps(spacing, below: width)
        var out: [String] = []
        switch config.style {
        case .blank:
            return []
        case .lined, .grid:
            out.append("<g stroke=\"\(paperLineColor)\" stroke-width=\"\(number(paperLineWidth))\">")
            for y in rows {
                out.append("<line x1=\"0\" y1=\"\(number(y))\" x2=\"\(number(width))\" y2=\"\(number(y))\"/>")
            }
            if config.style == .grid {
                for x in columns {
                    out.append("<line x1=\"\(number(x))\" y1=\"0\" x2=\"\(number(x))\" y2=\"\(number(height))\"/>")
                }
            }
        case .dotted:
            out.append("<g fill=\"\(paperDotColor)\">")
            let r = number(paperDotRadius)
            for y in rows {
                for x in columns {
                    out.append("<circle cx=\"\(number(x))\" cy=\"\(number(y))\" r=\"\(r)\"/>")
                }
            }
        }
        out.append("</g>")
        return out
    }

    /// spacing, 2 * spacing, ... strictly below `limit`. Multiplying keeps positions exact.
    private static func steps(_ spacing: Double, below limit: Double) -> [Double] {
        var values: [Double] = []
        var k = 1.0
        while k * spacing < limit {
            values.append(k * spacing)
            k += 1
        }
        return values
    }

    // MARK: Ink

    private static func path(_ stroke: StrokeRecord) -> String? {
        let transform = affine(stroke.transform)
        let points = stroke.points.filter { $0.count >= 2 }.map { apply(transform, $0) }
        guard let first = points.first else { return nil }
        // A single point becomes a zero-length segment, which round caps draw as a dot.
        let rest = points.count > 1 ? points.dropFirst() : [first]
        var d = "M\(number(first.x)) \(number(first.y))"
        for p in rest { d += " L\(number(p.x)) \(number(p.y))" }

        let opacity = stroke.points.map { PointField.value($0, PointField.opacity) }.reduce(0, +)
            / Double(stroke.points.count)
        let rgba = stroke.colorRGBA
        let channel = { (i: Int) -> Int in
            Int((unit(i < rgba.count ? rgba[i] : 0) * 255).rounded())
        }
        let alpha = rgba.count >= 4 ? unit(rgba[3]) : 1
        let width = stroke.baseWidthPt.isFinite && stroke.baseWidthPt > 0 ? stroke.baseWidthPt : 1
        return "<path d=\"\(d)\" stroke=\"rgb(\(channel(0)),\(channel(1)),\(channel(2)))\""
            + " stroke-opacity=\"\(number(alpha * unit(opacity)))\" stroke-width=\"\(number(width))\""
            + " stroke-linecap=\"round\" stroke-linejoin=\"round\" fill=\"none\"/>"
    }

    private struct Affine { var a, b, c, d, tx, ty: Double }

    /// `[a, b, c, d, tx, ty]`: x' = a*x + c*y + tx, y' = b*x + d*y + ty. Anything malformed is identity.
    private static func affine(_ values: [Double]) -> Affine {
        guard values.count == 6, values.allSatisfy(\.isFinite) else { return Affine(a: 1, b: 0, c: 0, d: 1, tx: 0, ty: 0) }
        return Affine(a: values[0], b: values[1], c: values[2], d: values[3], tx: values[4], ty: values[5])
    }

    private static func apply(_ t: Affine, _ point: [Double]) -> (x: Double, y: Double) {
        let x = point[PointField.x], y = point[PointField.y]
        return (t.a * x + t.c * y + t.tx, t.b * x + t.d * y + t.ty)
    }

    // MARK: Text

    private static func text(_ box: TextBox) -> String {
        let size = box.fontSizePt.isFinite && box.fontSizePt > 0 ? box.fontSizePt : defaultFontSize
        let lines = box.text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
        var out = "<text font-family=\"\(fontFamily)\" font-size=\"\(number(size))\" fill=\"\(textColor)\""
            + " xml:space=\"preserve\">"
        for (index, line) in lines.enumerated() {
            let baseline = box.y + size + Double(index) * size * lineHeight
            out += "<tspan x=\"\(number(box.x))\" y=\"\(number(baseline))\">\(escape(line))</tspan>"
        }
        return out + "</text>"
    }

    /// XML-escapes text and drops characters XML 1.0 cannot hold.
    static func escape(_ text: String) -> String {
        var out = ""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            case "'": out += "&apos;"
            default:
                let v = scalar.value
                if v == 0x9 || v == 0xA || v == 0xD || (v >= 0x20 && v != 0xFFFE && v != 0xFFFF) {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        return out
    }

    // MARK: Numbers

    /// At most 2 decimals, no trailing zeros, no locale, no `-0`: deterministic across platforms.
    static func number(_ value: Double) -> String {
        guard value.isFinite else { return "0" }
        let hundredths = Int64((min(max(value, -1e15), 1e15) * 100).rounded())
        if hundredths == 0 { return "0" }
        let sign = hundredths < 0 ? "-" : ""
        let magnitude = hundredths.magnitude
        let whole = magnitude / 100, fraction = magnitude % 100
        if fraction == 0 { return "\(sign)\(whole)" }
        if fraction % 10 == 0 { return "\(sign)\(whole).\(fraction / 10)" }
        return "\(sign)\(whole).\(fraction < 10 ? "0" : "")\(fraction)"
    }

    private static func unit(_ value: Double) -> Double {
        value.isFinite ? min(max(value, 0), 1) : 0
    }
}
