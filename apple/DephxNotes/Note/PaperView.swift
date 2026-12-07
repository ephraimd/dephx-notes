import UIKit
import DephxKit

/// Page and pattern colors. Subtle lines in light mode, softer still in dark mode.
enum PaperPalette {
    /// Warm paper white in light mode, the system background in dark mode.
    static let page = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor.systemBackground.resolvedColor(with: traits)
            : UIColor(red: 0.992, green: 0.986, blue: 0.968, alpha: 1)
    }

    static let line = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 1, alpha: 0.14)
            : UIColor(red: 0.42, green: 0.50, blue: 0.62, alpha: 0.30)
    }

    static let dot = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 1, alpha: 0.26)
            : UIColor(red: 0.42, green: 0.50, blue: 0.62, alpha: 0.55)
    }
}

/// The paper pattern drawn behind the ink.
///
/// Lives inside the canvas (inserted at index 0) and is positioned in content coordinates, so a
/// line at page point y always sits at content point y x zoom, exactly where ink at that page point
/// is drawn. It only ever covers the visible part of the page (see `PageGeometry.paperBand`).
final class PaperView: UIView {
    var paper: PaperConfig {
        didSet { if paper != oldValue { setNeedsDisplay() } }
    }

    private var zoomScale: CGFloat = 1
    /// Index of the first pattern row and column in the band, relative to the page origin.
    private var firstRow = 0
    private var firstColumn = 0

    /// Pattern line width in page points; scales with zoom like real paper.
    private static let lineWidthPt: CGFloat = 0.5
    private static let dotRadiusPt: CGFloat = 1.1

    init(paper: PaperConfig) {
        self.paper = paper
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isOpaque = true
        backgroundColor = PaperPalette.page
        contentMode = .redraw
        layer.anchorPoint = .zero
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: PaperView, _) in
            view.setNeedsDisplay()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private var period: CGFloat { CGFloat(paper.lineSpacingPt) * zoomScale }

    /// Moves the band to cover `visible` (content points). Redraws only when the pattern itself
    /// changes (zoom, view size, or the band touching the page top or left edge), never on a plain scroll.
    func cover(visible: CGRect, zoomScale newZoom: CGFloat) {
        let newPeriod = CGFloat(paper.lineSpacingPt) * newZoom
        let band = PageGeometry.paperBand(covering: visible, period: newPeriod)
        let row = newPeriod > 0 ? Int((band.minY / newPeriod).rounded()) : 0
        let column = newPeriod > 0 ? Int((band.minX / newPeriod).rounded()) : 0
        // Rows and columns at or above the page edge are skipped while drawing, so the band's
        // content only depends on them when it reaches the edge.
        let needsRedraw = newZoom != zoomScale
            || band.size != bounds.size
            || min(row, 1) != min(firstRow, 1)
            || min(column, 1) != min(firstColumn, 1)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        bounds = CGRect(origin: .zero, size: band.size)
        center = band.origin
        CATransaction.commit()

        zoomScale = newZoom
        firstRow = row
        firstColumn = column
        if needsRedraw { setNeedsDisplay() }
    }

    override func draw(_ rect: CGRect) {
        guard paper.style != .blank, let context = UIGraphicsGetCurrentContext() else { return }
        let step = period
        guard step >= 2 else { return }

        // Local index j in the band is page row firstRow + j; row 0 is the page edge and is not drawn.
        let rows = rangeOfIndices(from: rect.minY, to: rect.maxY, step: step, first: firstRow)
        let columns = rangeOfIndices(from: rect.minX, to: rect.maxX, step: step, first: firstColumn)
        let lineWidth = max(Self.lineWidthPt * zoomScale, 1 / max(traitCollection.displayScale, 1))

        PaperPattern.draw(paper.style, in: context, rect: rect,
                          rows: rows.map { CGFloat($0) * step }, columns: columns.map { CGFloat($0) * step },
                          lineWidth: lineWidth,
                          dotRadius: max(Self.dotRadiusPt * zoomScale, 1 / max(traitCollection.displayScale, 1)),
                          lineColor: PaperPalette.line.resolvedColor(with: traitCollection),
                          dotColor: PaperPalette.dot.resolvedColor(with: traitCollection))
    }

    /// Local pattern indices whose lines fall inside [from, to], skipping the page edge and above.
    private func rangeOfIndices(from: CGFloat, to: CGFloat, step: CGFloat, first: Int) -> [Int] {
        let low = max(Int((from / step).rounded(.down)), 1 - first, 0)
        let high = Int((to / step).rounded(.up))
        guard high >= low else { return [] }
        return Array(low...high)
    }
}

/// The one place the Lines & Grids pattern is drawn, used by the page and by gallery thumbnails.
/// Callers pass the line positions in the context's coordinates.
enum PaperPattern {
    static func draw(_ style: PaperStyle, in context: CGContext, rect: CGRect, rows: [CGFloat], columns: [CGFloat],
                     lineWidth: CGFloat, dotRadius: CGFloat, lineColor: UIColor, dotColor: UIColor) {
        switch style {
        case .blank:
            return
        case .lined, .grid:
            context.setStrokeColor(lineColor.cgColor)
            context.setLineWidth(lineWidth)
            for y in rows {
                context.move(to: CGPoint(x: rect.minX, y: y))
                context.addLine(to: CGPoint(x: rect.maxX, y: y))
            }
            if style == .grid {
                for x in columns {
                    context.move(to: CGPoint(x: x, y: rect.minY))
                    context.addLine(to: CGPoint(x: x, y: rect.maxY))
                }
            }
            context.strokePath()
        case .dotted:
            context.setFillColor(dotColor.cgColor)
            for y in rows {
                for x in columns {
                    context.addEllipse(in: CGRect(x: x - dotRadius, y: y - dotRadius, width: dotRadius * 2, height: dotRadius * 2))
                }
            }
            context.fillPath()
        }
    }

    /// Page-coordinate positions of the pattern inside `rect`, starting one spacing from the page edge.
    static func positions(spacing: CGFloat, from low: CGFloat, to high: CGFloat) -> [CGFloat] {
        guard spacing >= 2 else { return [] }
        let first = max(1, Int((low / spacing).rounded(.down)))
        let last = Int((high / spacing).rounded(.up))
        guard last >= first else { return [] }
        return (first...last).map { CGFloat($0) * spacing }
    }
}
