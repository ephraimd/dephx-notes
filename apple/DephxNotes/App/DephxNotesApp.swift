import SwiftUI
import PencilKit
import DephxKit

/// TEMPORARY entry point: opens one note held in memory so the writing page can be built and
/// checked before storage and the library exist. Replace with the library (plan Task 5).
@main
struct DephxNotesApp: App {
    var body: some Scene {
        WindowGroup {
            temporaryNote
        }
    }

    @ViewBuilder
    private var temporaryNote: some View {
        #if DEBUG
        let options = DebugLaunchOptions.current()
        NoteScreen(title: "",
                   paper: options.paper,
                   drawing: options.sample ? DebugSampleDrawing.make(paper: options.paper) : PKDrawing(),
                   drawWithFinger: options.drawWithFinger,
                   initialZoomFactor: options.zoomFactor)
        #else
        NoteScreen(title: "", paper: .default, drawing: PKDrawing())
        #endif
    }
}
