import AppKit
import SwiftUI

/// A file row under the pointer: what Space shows in Quick Look, and what Command K offers as "This item".
struct PointedFile: Equatable {
    var path: String
    var name: String
}

extension View {
    /// Marks a file row. While the pointer is over it, Space previews the file (as in Finder) and Command K lists its
    /// actions first. Reading only: nothing here moves a file.
    func pointsAt(path: String, name: String) -> some View { modifier(PointsAt(file: PointedFile(path: path, name: name))) }
}

private struct PointsAt: ViewModifier {
    var file: PointedFile
    @Environment(AppModel.self) private var app: AppModel?

    func body(content: Content) -> some View {
        content
            .onHover { inside in
                guard let app else { return }
                if inside {
                    app.pointed = file
                } else if app.pointed == file {
                    app.pointed = nil
                }
            }
            // A row that goes (cleaned, narrowed away, another page) sends no hover exit.
            .onDisappear { if app?.pointed == file { app?.pointed = nil } }
    }
}

/// Space over a file row opens Quick Look on it, and Space again closes it, as in Finder. Never while typing, while the
/// command bar is open or over a sheet (the review deck has its own Quick Look).
@MainActor enum SpacePreview {
    private static var monitor: Any?

    static func install(_ app: AppModel) {
        guard monitor == nil else { return }
        // AppKit hands local monitors their events on the main thread.
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak app] event in
            handle(event, app) ? nil : event
        }
    }

    /// Whether Space was taken here.
    private static func handle(_ event: NSEvent, _ app: AppModel?) -> Bool {
        guard let app, event.keyCode == 49 else { return false }
        let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard mods.isEmpty, !app.paletteOpen, let window = NSApp.keyWindow else { return false }
        // Typing, or a focused button or tick, keeps its Space.
        if window.firstResponder is NSText || window.firstResponder is NSControl { return false }
        if app.previewURL != nil {
            app.previewURL = nil
            return true
        }
        // Only over the main window's rows, or a popover it holds: never in Settings, another window or over a sheet.
        guard window.isMainWindow || window.parent?.isMainWindow == true, window.attachedSheet == nil, window.sheetParent == nil,
            let file = app.pointed
        else { return false }
        app.previewURL = URL(fileURLWithPath: (file.path as NSString).expandingTildeInPath)
        return true
    }
}
