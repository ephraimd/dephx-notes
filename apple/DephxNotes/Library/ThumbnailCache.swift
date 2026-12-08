import DephxKit
import PencilKit
import UIKit

/// Gallery thumbnails of the top of each page. Kept in the OS caches folder (never in the vault),
/// keyed by note id and modified time, so an edited note gets a fresh one. Rendered off the main thread,
/// one at a time, in light appearance so cards look like paper in both modes.
actor ThumbnailCache {
    static let shared = ThumbnailCache()

    /// The part of the page a card shows: full page width, a little less tall than wide.
    static let pageAspect: CGFloat = 0.93
    private static let renderScale: CGFloat = 0.5

    /// Bounded, and emptied by the system under memory pressure.
    private let memory: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 150
        return cache
    }()

    func image(for note: NoteSummary, store: VaultStore) -> UIImage? {
        let key = "\(note.id)-\(Int(note.modified.timeIntervalSince1970))"
        if let cached = memory.object(forKey: key as NSString) { return cached }
        let file = Self.directory(for: store.root).appendingPathComponent("\(key).png")
        if let data = try? Data(contentsOf: file), let image = UIImage(data: data) {
            memory.setObject(image, forKey: key as NSString)
            return image
        }
        guard case .loaded(let bundle)? = try? store.loadNote(note) else { return nil }
        let image = Self.render(drawing: bundle.drawing, paper: bundle.document.paper)
        memory.setObject(image, forKey: key as NSString)
        if let png = image.pngData() {
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? png.write(to: file, options: .atomic)
        }
        return image
    }

    static func directory(for vault: URL) -> URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return caches.appendingPathComponent("dephx-notes")
            .appendingPathComponent(Hashing.sha256Hex(Data(vault.standardizedFileURL.path.utf8)))
            .appendingPathComponent("thumbs")
    }

    static func render(drawing: PKDrawing, paper: PaperConfig) -> UIImage {
        let pageWidth = CGFloat(paper.canvasWidthPt)
        let rect = CGRect(x: 0, y: 0, width: pageWidth, height: pageWidth * pageAspect)
        let format = UIGraphicsImageRendererFormat()
        format.scale = renderScale
        var ink = UIImage()
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            ink = drawing.image(from: rect, scale: renderScale)
        }
        return UIGraphicsImageRenderer(size: rect.size, format: format).image { context in
            PaperPalette.page.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light)).setFill()
            context.fill(rect)
            let light = UITraitCollection(userInterfaceStyle: .light)
            let spacing = CGFloat(paper.lineSpacingPt)
            PaperPattern.draw(paper.style, in: context.cgContext, rect: rect,
                              rows: PaperPattern.positions(spacing: spacing, from: rect.minY, to: rect.maxY),
                              columns: PaperPattern.positions(spacing: spacing, from: rect.minX, to: rect.maxX),
                              lineWidth: 1, dotRadius: 1.6,
                              lineColor: PaperPalette.line.resolvedColor(with: light),
                              dotColor: PaperPalette.dot.resolvedColor(with: light))
            ink.draw(in: rect)
        }
    }
}
