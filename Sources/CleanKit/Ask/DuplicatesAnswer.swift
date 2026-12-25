// The answer to "do I have duplicate files", from the Duplicates finder. Written by code. It proposes only: the page it
// points to asks about every copy by name, and moves nothing without a yes there.
import Foundation

enum DuplicatesAnswer {
    static func answer(_ report: DuplicateReport?) -> AskAnswer {
        guard let report else {
            return AskAnswer(
                text: "LightMac has not looked for duplicate files yet. Clean > Duplicate files compares the files in "
                    + "Downloads, Desktop and Documents, after it tells you why it reads them.",
                items: [], source: .rules, next: .duplicates)
        }
        return AskAnswer(text: text(report), items: [], source: .rules, next: .duplicates)
    }

    static func text(_ r: DuplicateReport) -> String {
        var out: [String] = []
        let n = r.groups.count
        if n == 0 {
            out.append("No file in Downloads, Desktop or Documents is saved twice with the same bytes.")
        } else {
            out.append(
                (n == 1 ? "Yes: 1 file is" : "Yes: \(n) files are") + " saved more than once, "
                    + "\(AskTools.size(r.extra)) in extra copies. One copy of each always stays.")
            let ticked = r.ticked.filter { $0.stays == nil }
            if ticked.isEmpty {
                out.append("None is a numbered copy in Downloads, so nothing is selected for you: look at the list and pick.")
            } else {
                let bytes = ticked.reduce(UInt64(0)) { $0 + $1.onDisk }
                out.append(
                    "\(ticked.count == 1 ? "1 numbered copy" : "\(ticked.count) numbered copies") in Downloads, "
                        + "\(AskTools.size(bytes)), can go to the Trash. Review them and confirm; Undo puts them back.")
            }
        }
        if !r.shared.isEmpty {
            out.append(
                "\(r.shared.count == 1 ? "1 set of copies shares" : "\(r.shared.count) sets of copies share") its space on disk "
                    + "(clones or hard links): removing one frees nothing, so they are not offered.")
        }
        if r.stopped { out.append("The last look was stopped before the end, so there may be more.") }
        return out.joined(separator: " ")
    }
}
