// The answer to "what starts with my Mac", from the startup list, in the Startup screen's names and words.
// Written by code. It never removes anything itself: it points to the screen, where the user's own items can be
// stopped, and to Login Items in System Settings.
import Foundation

enum StartupAnswer {
    static func answer(_ report: StartupReport?) -> AskAnswer {
        guard let report else {
            return AskAnswer(
                text: "Apps > Startup shows what starts by itself when your Mac starts or you log in.", items: [], source: .rules,
                next: .startup)
        }
        return AskAnswer(text: text(report), items: [], source: .rules, next: .startup)
    }

    static func text(_ r: StartupReport) -> String {
        let list = StartupList(r)
        var out: [String] = []
        let n = list.rows.count
        if n == 0 {
            out.append("Nothing outside Apple's own starts by itself with your Mac, as far as LightMac can read.")
        } else {
            out.append(
                n == 1
                    ? "1 app starts by itself when your Mac starts or you log in."
                    : "\(n) apps start by themselves when your Mac starts or you log in.")
            for (section, rows) in list.sections {
                out.append("\(section.title): \(names(rows)).")
            }
        }
        if let line = list.managedLine { out.append(line + ".") }
        if !r.unreadable.isEmpty {
            out.append("\(r.unreadable.count == 1 ? "1 item" : "\(r.unreadable.count) items") could not be read.")
        }
        out.append(
            "In Apps > Startup you can turn off your own items, or change the rest in Login Items in System Settings.")
        return out.joined(separator: " ")
    }

    /// "Zoom, Google and 2 more".
    private static func names(_ rows: [StartupRow]) -> String {
        let shown = rows.prefix(4).map(\.name)
        let all = rows.count > 4 ? shown + ["\(rows.count - 4) more"] : Array(shown)
        return all.formatted(.list(type: .and))
    }
}
