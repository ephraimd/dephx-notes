import Foundation

public enum PaperMetrics {
    /// Logical page width in points. The page is scaled to the screen width, so strokes keep
    /// their place on rotation and on every iPad size.
    public static let defaultCanvasWidth: Double = 820

    public static func spacing(style: PaperStyle, density: PaperDensity) -> Double {
        switch (style, density) {
        case (.blank, _): return 0
        case (.lined, .narrow): return 24
        case (.lined, .medium): return 32
        case (.lined, .wide): return 44
        case (.grid, .narrow), (.dotted, .narrow): return 20
        case (.grid, .medium), (.dotted, .medium): return 28
        case (.grid, .wide), (.dotted, .wide): return 40
        }
    }

    /// Zoom scale that makes the logical page exactly fill the visible width.
    public static func canvasScale(viewWidth: Double, canvasWidth: Double) -> Double {
        guard viewWidth > 0, canvasWidth > 0 else { return 1 }
        return viewWidth / canvasWidth
    }
}
