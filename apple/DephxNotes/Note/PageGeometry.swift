import CoreGraphics
import DephxKit

/// Pure page math for the writing canvas, kept free of UIKit so it can be unit tested.
///
/// Page points are the units strokes are stored in (the page is `paper.canvasWidthPt` wide).
/// Content points are page points times the canvas zoom scale.
///
/// Candidate to move into DephxKit next to `PaperMetrics` once the parallel work there lands.
enum PageGeometry {
    /// How far the writer can zoom in, relative to the zoom that fits the page width.
    static let maxZoomFactor: CGFloat = 3

    struct Viewport: Equatable {
        var zoomScale: CGFloat
        var contentOffset: CGPoint
    }

    /// Zoom scale that makes the page exactly fill the view width.
    static func fitScale(viewWidth: CGFloat, pageWidth: CGFloat) -> CGFloat {
        CGFloat(PaperMetrics.canvasScale(viewWidth: Double(viewWidth), canvasWidth: Double(pageWidth)))
    }

    /// Page height in page points: at least two screens, and one screen below the lowest ink.
    /// Never smaller than `current`, so the page never shrinks under the writer while open.
    static func grownPageHeight(current: CGFloat, inkMaxY: CGFloat?, viewportHeight: CGFloat) -> CGFloat {
        var target = 2 * viewportHeight
        if let inkMaxY { target = max(target, inkMaxY + viewportHeight) }
        return max(current, target)
    }

    /// New zoom and offset after the view width changes (rotation, Split View, Stage Manager).
    /// Keeps the zoom relative to fit and keeps the same page point at the top-left corner.
    static func refit(zoomScale: CGFloat, contentOffset: CGPoint, oldFit: CGFloat, newFit: CGFloat) -> Viewport {
        let relative = oldFit > 0 ? min(max(zoomScale / oldFit, 1), maxZoomFactor) : 1
        let newZoom = newFit * relative
        let scale = zoomScale > 0 ? newZoom / zoomScale : 1
        return Viewport(zoomScale: newZoom,
                        contentOffset: CGPoint(x: contentOffset.x * scale, y: contentOffset.y * scale))
    }

    static func clampedOffset(_ offset: CGPoint, contentSize: CGSize, viewSize: CGSize) -> CGPoint {
        let maxX = max(0, contentSize.width - viewSize.width)
        let maxY = max(0, contentSize.height - viewSize.height)
        return CGPoint(x: min(max(offset.x, 0), maxX), y: min(max(offset.y, 0), maxY))
    }

    /// The rect (content points) the paper view should cover.
    ///
    /// The visible rect is grown outward so the band starts exactly on the pattern and has a size
    /// that depends only on the view size and the pattern period. The drawn pattern is then
    /// identical wherever the page is scrolled: scrolling only moves the band, it never redraws it.
    static func paperBand(covering visible: CGRect, period: CGFloat) -> CGRect {
        guard period > 0 else { return visible }
        let minX = (visible.minX / period).rounded(.down) * period
        let minY = (visible.minY / period).rounded(.down) * period
        let width = ((visible.width / period).rounded(.up) + 1) * period
        let height = ((visible.height / period).rounded(.up) + 1) * period
        return CGRect(x: minX, y: minY, width: width, height: height)
    }
}
