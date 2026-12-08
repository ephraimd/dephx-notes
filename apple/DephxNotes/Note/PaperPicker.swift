import SwiftUI
import DephxKit

/// Lines & Grids: a toolbar button that opens a popover of paper previews, as in Apple Notes.
/// A popover (not a menu) so each choice shows what the page will look like.
struct PaperPicker: View {
    @Binding var paper: PaperConfig
    /// Owned by the screen: toolbar items can be rebuilt, which would drop state kept here.
    @Binding var showing: Bool

    var body: some View {
        Button { showing = true } label: {
            Label("Lines & Grids", systemImage: "squareshape.split.3x3")
        }
        .popover(isPresented: $showing, arrowEdge: .top) {
            PaperChoices(paper: $paper) { showing = false }
                .presentationCompactAdaptation(.popover)
        }
    }
}

private struct PaperChoices: View {
    @Binding var paper: PaperConfig
    let done: () -> Void

    private struct Row: Identifiable {
        let title: String
        let style: PaperStyle
        let sizes: [(density: PaperDensity, title: String)]
        var id: String { title }
    }

    private static let rows: [Row] = [
        Row(title: "Lines", style: .lined, sizes: [(.narrow, "Narrow"), (.medium, "Medium"), (.wide, "Wide")]),
        Row(title: "Grid", style: .grid, sizes: [(.narrow, "Small"), (.medium, "Medium"), (.wide, "Large")]),
        Row(title: "Dots", style: .dotted, sizes: [(.narrow, "Small"), (.medium, "Medium"), (.wide, "Large")]),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Lines & Grids").font(.headline)
            HStack(spacing: 12) {
                tile(style: .blank, density: paper.density, title: "Blank")
                Spacer(minLength: 0)
            }
            ForEach(Self.rows) { row in
                VStack(alignment: .leading, spacing: 6) {
                    Text(row.title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    HStack(spacing: 12) {
                        ForEach(row.sizes, id: \.density) { size in
                            tile(style: row.style, density: size.density, title: size.title,
                                 accessibility: "\(row.title), \(size.title)")
                        }
                    }
                }
            }
            Divider()
            Button {
                Preferences.setDefaultPaper(paper)
                done()
            } label: {
                Label("Use for New Notes", systemImage: "checkmark.rectangle.stack")
            }
            .frame(minHeight: 44)
        }
        .padding(20)
        .frame(width: 320)
    }

    private func isCurrent(_ style: PaperStyle, _ density: PaperDensity) -> Bool {
        style == .blank ? paper.style == .blank : (paper.style == style && paper.density == density)
    }

    private func tile(style: PaperStyle, density: PaperDensity, title: String, accessibility: String? = nil) -> some View {
        let selected = isCurrent(style, density)
        return Button {
            paper = paper.with(style: style, density: density)
        } label: {
            VStack(spacing: 6) {
                PaperSwatch(style: style, spacing: CGFloat(PaperMetrics.spacing(style: style, density: density)) * 0.5)
                    .frame(width: 84, height: 64)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(Color(.separator)), lineWidth: selected ? 2.5 : 1))
                Text(title).font(.caption).foregroundStyle(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibility ?? title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A small picture of a paper pattern, drawn with the same code as the page.
private struct PaperSwatch: View {
    let style: PaperStyle
    let spacing: CGFloat

    var body: some View {
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size)
            context.fill(Path(rect), with: .color(Color(uiColor: PaperPalette.page)))
            context.withCGContext { cg in
                PaperPattern.draw(style, in: cg, rect: rect,
                                  rows: PaperPattern.positions(spacing: spacing, from: 0, to: size.height),
                                  columns: PaperPattern.positions(spacing: spacing, from: 0, to: size.width),
                                  lineWidth: 1, dotRadius: 1.3,
                                  lineColor: PaperPalette.line, dotColor: PaperPalette.dot)
            }
        }
        .accessibilityHidden(true)
    }
}
