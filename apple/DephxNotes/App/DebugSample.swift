#if DEBUG
import UIKit
import PencilKit
import DephxKit

/// Debug-only launch arguments for checking the page in the simulator, for example:
/// `xcrun simctl launch booted com.dephx.notes -debugPaper grid.medium -debugSample YES -debugZoom 2`
struct DebugLaunchOptions {
    var paper: PaperConfig = .default
    var zoomFactor: CGFloat = 1
    var sample = false
    var preachingMode: String?

    static func current(defaults: UserDefaults = .standard) -> DebugLaunchOptions {
        var options = DebugLaunchOptions()
        if let value = defaults.string(forKey: "debugPaper") {
            let parts = value.split(separator: ".").map(String.init)
            if let style = parts.first.flatMap(PaperStyle.init(rawValue:)) {
                let density = parts.count > 1 ? PaperDensity(rawValue: parts[1]) ?? .medium : .medium
                options.paper = PaperConfig(style: style, density: density)
            }
        }
        let zoom = defaults.double(forKey: "debugZoom")
        if zoom > 0 { options.zoomFactor = CGFloat(zoom) }
        options.sample = defaults.bool(forKey: "debugSample")
        options.preachingMode = defaults.string(forKey: "debugPreaching")
        return options
    }
}

/// Programmatic strokes placed exactly on the paper pattern, so a screenshot shows at a glance
/// whether paper and ink line up: every red rule should sit on a paper line, every blue rule on a
/// grid column, every cross on a dot.
enum DebugSampleDrawing {
    static func make(paper: PaperConfig) -> PKDrawing {
        let step = paper.lineSpacingPt > 0 ? CGFloat(paper.lineSpacingPt) : 32
        var strokes: [PKStroke] = []

        for row in [3, 6, 9] {
            let y = CGFloat(row) * step
            strokes.append(line(from: CGPoint(x: step, y: y), to: CGPoint(x: 20 * step, y: y), color: .systemRed))
        }
        for column in [4, 8, 16] {
            let x = CGFloat(column) * step
            strokes.append(line(from: CGPoint(x: x, y: 2 * step), to: CGPoint(x: x, y: 10 * step), color: .systemBlue))
        }
        for (column, row) in [(12, 12), (13, 12), (14, 12), (12, 13)] {
            let c = CGPoint(x: CGFloat(column) * step, y: CGFloat(row) * step)
            strokes.append(line(from: CGPoint(x: c.x - 5, y: c.y), to: CGPoint(x: c.x + 5, y: c.y), color: .label))
            strokes.append(line(from: CGPoint(x: c.x, y: c.y - 5), to: CGPoint(x: c.x, y: c.y + 5), color: .label))
        }
        strokes.append(wave(baseline: 15 * step, height: step * 0.7, from: step, to: 18 * step))
        // Far down the page: the page must open tall enough to reach it with a screen to spare.
        strokes.append(line(from: CGPoint(x: step, y: 1500), to: CGPoint(x: 10 * step, y: 1500), color: .systemGreen))
        return PKDrawing(strokes: strokes)
    }

    private static func line(from start: CGPoint, to end: CGPoint, color: UIColor) -> PKStroke {
        let count = max(2, Int(hypot(end.x - start.x, end.y - start.y) / 4))
        let points = (0...count).map { i -> CGPoint in
            let t = CGFloat(i) / CGFloat(count)
            return CGPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t)
        }
        return stroke(points, color: color, width: 1.5)
    }

    private static func wave(baseline: CGFloat, height: CGFloat, from: CGFloat, to: CGFloat) -> PKStroke {
        let points = stride(from: from, through: to, by: 3).map { x in
            CGPoint(x: x, y: baseline - height * CGFloat(abs(sin(Double(x) / 18))))
        }
        return stroke(points, color: .label, width: 2.5)
    }

    private static func stroke(_ points: [CGPoint], color: UIColor, width: CGFloat) -> PKStroke {
        let controlPoints = points.enumerated().map { index, location in
            PKStrokePoint(location: location, timeOffset: Double(index) * 0.01,
                          size: CGSize(width: width, height: width), opacity: 1, force: 1,
                          azimuth: 0, altitude: .pi / 2)
        }
        return PKStroke(ink: PKInk(.monoline, color: color),
                        path: PKStrokePath(controlPoints: controlPoints, creationDate: Date()))
    }
}
/// `-debugSample YES` opens a fresh throwaway vault in the temporary folder with one note holding the
/// sample strokes, through the real save and load path. Never touches the person's notes.
extension AppModel {
    func startDebugSample() {
        let options = DebugLaunchOptions.current()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("dephx-debug-notes")
        try? FileManager.default.removeItem(at: root)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let store = VaultStore(root: root)
        var opened: NoteSummary?
        if let note = try? store.createNote(title: "Paper check", in: "", paper: options.paper),
           case .loaded(let bundle)? = try? store.loadNote(note) {
            opened = (try? store.saveNote(summary: note, drawing: DebugSampleDrawing.make(paper: options.paper),
                                          paper: options.paper, expectedStrokesHash: bundle.strokesHashAtLoad))?.summary
        }
        connectForDebug(root, open: opened)
        if let mode = options.preachingMode {
            preaching.loadDebugSample(expanded: mode == "expanded")
        }
    }
}
#endif
