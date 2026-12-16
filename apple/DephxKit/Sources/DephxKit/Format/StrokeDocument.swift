import Foundation

/// Paper pattern drawn behind the ink.
public enum PaperStyle: String, Codable, CaseIterable, Sendable {
    case blank, lined, grid, dotted
}

/// How tight the paper pattern is. Grid and dotted paper call these small, medium and large in the UI.
public enum PaperDensity: String, Codable, CaseIterable, Sendable {
    case narrow, medium, wide
}

public struct PaperConfig: Codable, Equatable, Hashable, Sendable {
    public var style: PaperStyle
    public var density: PaperDensity
    public var lineSpacingPt: Double
    public var canvasWidthPt: Double
    public var canvasHeightPt: Double

    public init(style: PaperStyle,
                density: PaperDensity,
                canvasWidthPt: Double = PaperMetrics.defaultCanvasWidth,
                canvasHeightPt: Double = 0) {
        self.style = style
        self.density = density
        self.lineSpacingPt = PaperMetrics.spacing(style: style, density: density)
        self.canvasWidthPt = canvasWidthPt
        self.canvasHeightPt = canvasHeightPt
    }

    public static let `default` = PaperConfig(style: .lined, density: .medium)

    /// A copy with a different pattern; spacing is recomputed, page size is kept.
    public func with(style: PaperStyle, density: PaperDensity) -> PaperConfig {
        PaperConfig(style: style, density: density, canvasWidthPt: canvasWidthPt, canvasHeightPt: canvasHeightPt)
    }

    enum CodingKeys: String, CodingKey {
        case style, density
        case lineSpacingPt = "line_spacing_pt"
        case canvasWidthPt = "canvas_width_pt"
        case canvasHeightPt = "canvas_height_pt"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Unknown values from a newer app fall back to safe defaults instead of failing the whole note.
        style = PaperStyle(rawValue: (try? c.decode(String.self, forKey: .style)) ?? "") ?? .blank
        density = PaperDensity(rawValue: (try? c.decode(String.self, forKey: .density)) ?? "") ?? .medium
        lineSpacingPt = (try? c.decode(Double.self, forKey: .lineSpacingPt))
            ?? PaperMetrics.spacing(style: style, density: density)
        let width = (try? c.decode(Double.self, forKey: .canvasWidthPt)) ?? PaperMetrics.defaultCanvasWidth
        canvasWidthPt = width > 0 ? width : PaperMetrics.defaultCanvasWidth
        canvasHeightPt = (try? c.decode(Double.self, forKey: .canvasHeightPt)) ?? 0
    }
}

/// One stroke in portable form. See docs/vault-format.md for every field.
public struct StrokeRecord: Codable, Equatable, Sendable {
    public var tool: String
    public var inkIdentifier: String
    public var colorRGBA: [Double]
    public var baseWidthPt: Double
    public var transform: [Double]
    public var randomSeed: UInt32?
    /// Each point: [x, y, force, altitude, azimuth, width, time_offset_sec, height, opacity, secondary_scale, threshold].
    public var points: [[Double]]

    public init(tool: String, inkIdentifier: String, colorRGBA: [Double], baseWidthPt: Double,
                transform: [Double], randomSeed: UInt32?, points: [[Double]]) {
        self.tool = tool
        self.inkIdentifier = inkIdentifier
        self.colorRGBA = colorRGBA
        self.baseWidthPt = baseWidthPt
        self.transform = transform
        self.randomSeed = randomSeed
        self.points = points
    }

    enum CodingKeys: String, CodingKey {
        case tool
        case inkIdentifier = "ink_identifier"
        case colorRGBA = "color_rgba"
        case baseWidthPt = "base_width_pt"
        case transform
        case randomSeed = "random_seed"
        case points
    }
}

/// Indexes into a point tuple.
public enum PointField {
    public static let x = 0, y = 1, force = 2, altitude = 3, azimuth = 4, width = 5,
                      time = 6, height = 7, opacity = 8, secondaryScale = 9, threshold = 10
    public static let count = 11
    public static let minimumCount = 7

    /// Reads a field, applying the documented defaults for older or shorter tuples.
    public static func value(_ point: [Double], _ field: Int) -> Double {
        if field < point.count { return point[field] }
        switch field {
        case height: return value(point, width)
        case opacity: return 1
        case secondaryScale: return 1
        default: return 0
        }
    }
}

public struct TextBox: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public var text: String
    public var fontSizePt: Double

    public init(id: String = UUID().uuidString, x: Double, y: Double, width: Double, height: Double,
                text: String, fontSizePt: Double = 17) {
        self.id = id
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.text = text
        self.fontSizePt = fontSizePt
    }

    public var minY: Double { y }
    public var maxY: Double { y + height }

    enum CodingKeys: String, CodingKey {
        case id, x, y, width, height, text
        case fontSizePt = "font_size_pt"
    }
}

/// The canonical, cross-OS content of a handwritten note (strokes.json).
public struct StrokeDocument: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var noteId: String
    public var paper: PaperConfig
    public var strokes: [StrokeRecord]
    public var textBoxes: [TextBox]

    public init(schemaVersion: Int = StrokeDocument.currentSchemaVersion, noteId: String,
                paper: PaperConfig, strokes: [StrokeRecord] = [], textBoxes: [TextBox] = []) {
        self.schemaVersion = schemaVersion
        self.noteId = noteId
        self.paper = paper
        self.strokes = strokes
        self.textBoxes = textBoxes
    }

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case noteId = "note_id"
        case paper, strokes
        case textBoxes = "text_boxes"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decode(Int.self, forKey: .schemaVersion)
        noteId = try c.decode(String.self, forKey: .noteId)
        paper = (try? c.decode(PaperConfig.self, forKey: .paper)) ?? .default
        strokes = try c.decodeIfPresent([StrokeRecord].self, forKey: .strokes) ?? []
        textBoxes = try c.decodeIfPresent([TextBox].self, forKey: .textBoxes) ?? []
    }

    /// Compact, key-sorted JSON so identical content always hashes the same.
    public func encodedJSON() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    public static func decode(_ data: Data) throws -> StrokeDocument {
        try JSONDecoder().decode(StrokeDocument.self, from: data)
    }

    private static let schemaVersionKey = Data("\"schema_version\"".utf8)

    /// Reads `schema_version` from the file prefix in constant time without parsing thousands of
    /// strokes, falling back to full decoding only when an external writer placed the key later.
    static func peekSchemaVersion(_ data: Data) -> Int? {
        let prefix = data.prefix(1024)
        if let keyRange = prefix.range(of: schemaVersionKey) {
            var i = keyRange.upperBound
            let end = prefix.endIndex
            while i < end, prefix[i] == 0x20 || prefix[i] == 0x09 || prefix[i] == 0x0A || prefix[i] == 0x0D { i += 1 }
            guard i < end, prefix[i] == 0x3A /* ':' */ else { return (try? decode(data))?.schemaVersion }
            i += 1
            while i < end, prefix[i] == 0x20 || prefix[i] == 0x09 || prefix[i] == 0x0A || prefix[i] == 0x0D { i += 1 }
            let start = i
            while i < end, prefix[i] >= 0x30 && prefix[i] <= 0x39 { i += 1 }
            if i > start, let version = Int(String(decoding: prefix[start..<i], as: UTF8.self)) {
                return version
            }
        }
        return (try? decode(data))?.schemaVersion
    }
}
