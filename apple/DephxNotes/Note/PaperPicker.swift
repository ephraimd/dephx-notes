import SwiftUI
import DephxKit

/// Toolbar menu for the page pattern: Blank, Lines, Grid and Dots, with a checkmark on the current one.
struct PaperPicker: View {
    @Binding var paper: PaperConfig

    private struct Group: Identifiable {
        let title: String
        let style: PaperStyle
        let icon: String
        let sizes: [(density: PaperDensity, title: String)]
        var id: String { title }
    }

    private static let groups: [Group] = [
        Group(title: "Lines", style: .lined, icon: "line.3.horizontal",
              sizes: [(.narrow, "Narrow"), (.medium, "Medium"), (.wide, "Wide")]),
        Group(title: "Grid", style: .grid, icon: "squareshape.split.3x3",
              sizes: [(.narrow, "Small"), (.medium, "Medium"), (.wide, "Large")]),
        Group(title: "Dots", style: .dotted, icon: "circle.grid.3x3",
              sizes: [(.narrow, "Small"), (.medium, "Medium"), (.wide, "Large")]),
    ]

    var body: some View {
        Menu {
            Toggle(isOn: selection(style: .blank, density: paper.density)) {
                Label("Blank", systemImage: "square")
            }
            ForEach(Self.groups) { group in
                Section(group.title) {
                    ForEach(group.sizes, id: \.density) { size in
                        Toggle(isOn: selection(style: group.style, density: size.density)) {
                            Label(size.title, systemImage: group.icon)
                        }
                        .accessibilityLabel("\(group.title), \(size.title)")
                    }
                }
            }
            Divider()
            Button {
                Preferences.setDefaultPaper(paper)
            } label: {
                Label("Use for New Notes", systemImage: "checkmark.rectangle.stack")
            }
        } label: {
            Label("Lines & Grids", systemImage: "squareshape.split.3x3")
        }
    }

    private func isCurrent(style: PaperStyle, density: PaperDensity) -> Bool {
        style == .blank ? paper.style == .blank : (paper.style == style && paper.density == density)
    }

    private func selection(style: PaperStyle, density: PaperDensity) -> Binding<Bool> {
        Binding(
            get: { isCurrent(style: style, density: density) },
            set: { isOn in
                if isOn { paper = paper.with(style: style, density: density) }
            }
        )
    }
}
