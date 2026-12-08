import CoreGraphics
import Foundation
import PencilKit

#if canImport(UIKit)
import UIKit
typealias PlatformColor = UIColor
#else
import AppKit
typealias PlatformColor = NSColor
#endif

/// Where a reopened drawing came from. See "Reopening rules" in docs/vault-format.md.
public enum ReopenSource: Equatable, Sendable {
    /// The PencilKit cache, vouched for by a hash that matches strokes.json.
    case cache
    /// Rebuilt from strokes.json because the cache was missing, stale or unreadable.
    case rebuiltFromStrokes
    /// strokes.json is absent (or unreadable) and only the PencilKit cache could be read.
    case legacyCacheOnly
    /// Nothing readable on disk.
    case empty
}

public struct ReopenResult: Sendable {
    public var drawing: PKDrawing
    /// The decoded strokes.json, when it could be read.
    public var document: StrokeDocument?
    public var source: ReopenSource
    /// True when saving could destroy data this app cannot represent: never write the note back.
    public var readOnly: Bool

    public init(drawing: PKDrawing, document: StrokeDocument?, source: ReopenSource, readOnly: Bool) {
        self.drawing = drawing
        self.document = document
        self.source = source
        self.readOnly = readOnly
    }
}

/// Converts between PencilKit drawings and the portable strokes.json document, and applies the reopening rules.
public enum PencilKitBridge {

    // MARK: - PKDrawing -> StrokeDocument

    public static func document(from drawing: PKDrawing, noteId: String, paper: PaperConfig,
                                textBoxes: [TextBox]) -> StrokeDocument {
        StrokeDocument(noteId: noteId, paper: paper,
                       strokes: drawing.strokes.flatMap(records(for:)),
                       textBoxes: textBoxes)
    }

    /// One record per visible piece. A pixel-erased stroke carries a mask; the format has no masks,
    /// so each visible range becomes its own unmasked stroke.
    private static func records(for stroke: PKStroke) -> [StrokeRecord] {
        let path = stroke.path
        let pieces: [[PKStrokePoint]]
        if stroke.mask == nil {
            pieces = [Array(path)]
        } else {
            pieces = stroke.maskedPathRanges.map { visiblePoints(of: path, in: $0) }
        }
        return pieces.filter { !$0.isEmpty }.map { record(for: stroke, points: $0) }
    }

    /// Parametric values on a stroke path run from 0 at the first control point to count - 1 at the last.
    /// A piece keeps the original control points inside the range, with exact end points interpolated at its edges.
    private static func visiblePoints(of path: PKStrokePath, in range: ClosedRange<CGFloat>) -> [PKStrokePoint] {
        guard !path.isEmpty, range.upperBound > range.lowerBound else { return [] }
        var points = [path.interpolatedPoint(at: range.lowerBound)]
        let first = Int(range.lowerBound.rounded(.down)) + 1
        let last = Int(range.upperBound.rounded(.up)) - 1
        if first <= last {
            for index in max(first, path.startIndex)...min(last, path.endIndex - 1) { points.append(path[index]) }
        }
        points.append(path.interpolatedPoint(at: range.upperBound))
        return points
    }

    private static func record(for stroke: PKStroke, points: [PKStrokePoint]) -> StrokeRecord {
        let t = stroke.transform
        let averageWidth = points.map { Double($0.size.width) }.reduce(0, +) / Double(points.count)
        return StrokeRecord(tool: toolName(for: stroke.ink.inkType),
                            inkIdentifier: stroke.ink.inkType.rawValue,
                            colorRGBA: lightSRGBComponents(of: stroke.ink.color).map { round($0, 3) },
                            baseWidthPt: round(averageWidth, 2),
                            transform: [t.a, t.b, t.c, t.d, t.tx, t.ty].map { Double($0) },
                            randomSeed: stroke.randomSeed,
                            points: points.map(tuple(for:)))
    }

    private static func tuple(for point: PKStrokePoint) -> [Double] {
        var threshold: Double = 0
        if #available(iOS 26, macOS 26, *) { threshold = Double(point.threshold) }
        var values = [Double](repeating: 0, count: PointField.count)
        values[PointField.x] = round(point.location.x, 2)
        values[PointField.y] = round(point.location.y, 2)
        values[PointField.force] = round(point.force, 3)
        values[PointField.altitude] = round(point.altitude, 3)
        values[PointField.azimuth] = round(point.azimuth, 3)
        values[PointField.width] = round(point.size.width, 2)
        values[PointField.time] = round(point.timeOffset, 3)
        values[PointField.height] = round(point.size.height, 2)
        values[PointField.opacity] = round(point.opacity, 3)
        values[PointField.secondaryScale] = round(point.secondaryScale, 3)
        values[PointField.threshold] = round(threshold, 3)
        return values
    }

    private static func round<T: BinaryFloatingPoint>(_ value: T, _ decimals: Int) -> Double {
        let scale = pow(10, Double(decimals))
        return (Double(value) * scale).rounded() / scale
    }

    /// The color as it looks in light appearance, in sRGB, clamped to 0...1.
    static func lightSRGBComponents(of color: PlatformColor) -> [Double] {
        guard let srgb = CGColorSpace(name: CGColorSpace.sRGB) else { return [0, 0, 0, 1] }
        #if canImport(UIKit)
        let resolved = color.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light)).cgColor
        #else
        var resolved = color.cgColor
        NSAppearance(named: .aqua)?.performAsCurrentDrawingAppearance { resolved = color.cgColor }
        #endif
        guard let components = resolved.converted(to: srgb, intent: .defaultIntent, options: nil)?.components,
              components.count >= 4 else { return [0, 0, 0, 1] }
        return components.prefix(4).map { min(max(Double($0), 0), 1) }
    }

    // MARK: - StrokeDocument -> PKDrawing

    public static func drawing(from doc: StrokeDocument) -> PKDrawing {
        PKDrawing(strokes: doc.strokes.compactMap(stroke(from:)))
    }

    private static func stroke(from record: StrokeRecord) -> PKStroke? {
        let points = record.points
            .filter { $0.count >= PointField.minimumCount }
            .map { strokePoint(from: $0, useThreshold: true) }
        guard !points.isEmpty else { return nil }
        let ink = PKInk(inkType(identifier: record.inkIdentifier, tool: record.tool), color: color(from: record.colorRGBA))
        let path = PKStrokePath(controlPoints: points, creationDate: Date())
        let transform = affineTransform(from: record.transform)
        if let seed = record.randomSeed {
            return PKStroke(ink: ink, path: path, transform: transform, mask: nil, randomSeed: seed)
        }
        return PKStroke(ink: ink, path: path, transform: transform, mask: nil)
    }

    /// Builds one control point. `useThreshold` false is the path every OS before iPadOS 26 takes;
    /// it is a parameter so tests can exercise that path on a newer host.
    static func strokePoint(from tuple: [Double], useThreshold: Bool) -> PKStrokePoint {
        func v(_ field: Int) -> CGFloat { CGFloat(PointField.value(tuple, field)) }
        let location = CGPoint(x: v(PointField.x), y: v(PointField.y))
        let size = CGSize(width: v(PointField.width), height: v(PointField.height))
        let time = TimeInterval(v(PointField.time))
        if useThreshold, #available(iOS 26, macOS 26, *) {
            return PKStrokePoint(location: location, timeOffset: time, size: size, opacity: v(PointField.opacity),
                                 force: v(PointField.force), azimuth: v(PointField.azimuth),
                                 altitude: v(PointField.altitude), secondaryScale: v(PointField.secondaryScale),
                                 threshold: v(PointField.threshold))
        }
        return PKStrokePoint(location: location, timeOffset: time, size: size, opacity: v(PointField.opacity),
                             force: v(PointField.force), azimuth: v(PointField.azimuth),
                             altitude: v(PointField.altitude), secondaryScale: v(PointField.secondaryScale))
    }

    private static func color(from rgba: [Double]) -> PlatformColor {
        func c(_ i: Int, _ fallback: Double) -> CGFloat { CGFloat(i < rgba.count ? min(max(rgba[i], 0), 1) : fallback) }
        #if canImport(UIKit)
        return UIColor(red: c(0, 0), green: c(1, 0), blue: c(2, 0), alpha: c(3, 1))
        #else
        return NSColor(srgbRed: c(0, 0), green: c(1, 0), blue: c(2, 0), alpha: c(3, 1))
        #endif
    }

    private static func affineTransform(from values: [Double]) -> CGAffineTransform {
        guard values.count == 6 else { return .identity }
        return CGAffineTransform(a: values[0], b: values[1], c: values[2], d: values[3], tx: values[4], ty: values[5])
    }

    // MARK: - Ink names

    /// The portable tool name written to strokes.json. Inks this OS does not know become "other".
    public static func toolName(for inkType: PKInk.InkType) -> String {
        switch inkType {
        case .pen: return "pen"
        case .monoline: return "monoline"
        case .fountainPen: return "fountain_pen"
        case .watercolor: return "watercolor"
        case .pencil: return "pencil"
        case .marker: return "marker"
        case .crayon: return "crayon"
        default:
            if #available(iOS 26, macOS 26, *), inkType == .reed { return "reed" }
            return "other"
        }
    }

    /// The platform ink id wins (it round-trips inks the format has no name for), then the portable tool name,
    /// then the pen. An ink this OS cannot draw is never returned.
    static func inkType(identifier: String, tool: String) -> PKInk.InkType {
        if let type = PKInk.InkType(rawValue: identifier), toolName(for: type) != "other" { return type }
        switch tool {
        case "pen": return .pen
        case "monoline": return .monoline
        case "fountain_pen": return .fountainPen
        case "watercolor": return .watercolor
        case "pencil": return .pencil
        case "marker": return .marker
        case "crayon": return .crayon
        case "reed":
            if #available(iOS 26, macOS 26, *) { return .reed }
            return .pen
        default: return .pen
        }
    }

    // MARK: - Reopening

    /// Applies the reopening rules in docs/vault-format.md to the raw bytes of a note's sidecar files.
    /// Pure: reads nothing from disk, so it is safe to call off the main thread.
    public static func reopen(strokesJSON: Data?, pkdrawing: Data?, cachedHash: String?) -> ReopenResult {
        let cache = pkdrawing.flatMap { try? PKDrawing(data: $0) }

        guard let strokesJSON else {
            if let cache { return ReopenResult(drawing: cache, document: nil, source: .legacyCacheOnly, readOnly: false) }
            // A cache that exists but cannot be read is the only copy of the ink: never save over it.
            return ReopenResult(drawing: PKDrawing(), document: nil, source: .empty, readOnly: pkdrawing != nil)
        }

        guard let doc = try? StrokeDocument.decode(strokesJSON) else {
            if let cache { return ReopenResult(drawing: cache, document: nil, source: .legacyCacheOnly, readOnly: true) }
            return ReopenResult(drawing: PKDrawing(), document: nil, source: .empty, readOnly: true)
        }

        let readOnly = doc.schemaVersion > StrokeDocument.currentSchemaVersion
        if let cache, let cachedHash, cachedHash.lowercased() == Hashing.sha256Hex(strokesJSON) {
            return ReopenResult(drawing: cache, document: doc, source: .cache, readOnly: readOnly)
        }
        return ReopenResult(drawing: drawing(from: doc), document: doc, source: .rebuiltFromStrokes, readOnly: readOnly)
    }
}
