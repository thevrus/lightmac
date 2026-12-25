import CleanKit
import SwiftUI

// What was the Status page: its Health line now sits above Activity's cards, and the menu bar panel keeps the readings.

/// "Health: Excellent, 100 of 100" and the first thing that cost points. Reads only.
struct HealthLine: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let s = app.status
        HStack(alignment: .firstTextBaseline, spacing: Space.item) {
            VStack(alignment: .leading, spacing: Space.line) {
                Text("Health").font(Type.heading)
                Text(s.score?.notes.first?.text ?? "All checks passed").detail()
            }
            Spacer(minLength: Space.item)
            Text(s.score?.summary ?? "Reading").detail()
        }
        .help((s.score?.notes ?? []).map { "\($0.text) (\u{2212}\($0.points) points)" }.joined(separator: "\n"))
        .whileVisible { await s.watch() }
    }
}

extension HealthScore {
    /// "Excellent, 100 of 100": the word first, the number with its scale.
    var summary: String { "\(word), \(score) of 100" }
}

extension UInt64 {
    /// Memory is counted in powers of two, as Activity Monitor and "32 GB" on the box do.
    var memoryText: String {
        let gb = Double(self) / 1_073_741_824
        if gb >= 1 { return "\(gb.formatted(.number.precision(.fractionLength(0...(gb < 100 ? 1 : 0))))) GB" }
        return "\(Int((Double(self) / 1_048_576).rounded())) MB"
    }
}

// MARK: Processes

/// What can be done to a running app: the panel's Top apps opens these from its row.
struct ProcessActions: View {
    var row: ProcessRow
    var running: RunningApp?
    var quit: () -> Void
    var body: some View {
        if let running {
            if running.canQuit { Button("Quit", action: quit) }
            if let path = running.path { Button("Show in Finder") { Finder.reveal(path) } }
            Button("Copy Process Number") {
                Pasteboard.copy(String(running.pid))
            }
        } else {
            Text("Part of macOS or a background tool")
        }
        Button("Copy Name") {
            Pasteboard.copy(row.name)
        }
    }
}
