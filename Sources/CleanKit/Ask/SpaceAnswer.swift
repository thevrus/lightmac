// The answer to "what is System Data" and "where did my space go", from the breakdown. Report
// only: it names what takes the space and what to do, and never offers anything to delete.
import Foundation

public enum SpaceWords {
    /// What "not explained yet" holds, in three parts, with the numbers this run knows.
    public static func remainder(_ r: SpaceReport, fullDiskAccess: Bool) -> String {
        let n = r.unreadableFolders, c = r.cappedFolders, s = r.snapshotCount
        var unread = "\(plural(n, "folder")) that could not be read"
        if n > 0 && fullDiskAccess {
            unread += " (they belong to the system or other users)"
        } else if n > 0 {
            unread += " (with Full Disk Access, LightMac can measure these too)"
        }
        let capped = "the unread part of \(plural(c, "folder")) marked \"or more\" (how much is not known)"
        let system =
            s > 0
            ? "system files and \(s == 1 ? "1 local snapshot" : "\(s) local snapshots") this screen cannot read (a snapshot's size needs admin)"
            : "system files this screen cannot read"
        return "It holds \(unread); \(capped); and \(system). A copy that shares its space with a snapshot or a folder not read here "
            + "is not counted, and a file shared between two groups above is counted in neither, since each group is measured on its own."
    }

}

enum SpaceAnswer {
    static func answer(_ report: SpaceReport?) -> AskAnswer {
        let intro = "System Data is what macOS does not sort into its other storage categories, and Apple does not say how it counts it."
        guard let report else {
            return AskAnswer(
                text: intro + " Open Analyze > System Data to see what it holds on this Mac.", items: [], source: .rules,
                next: .systemData)
        }
        return AskAnswer(text: intro + " " + text(report), items: [], source: .rules, next: .systemData)
    }

    /// "On this Mac the biggest parts are …", the snapshots, purgeable space and what is not explained.
    static func text(_ r: SpaceReport) -> String {
        var out: [String] = []
        let measured = r.systemData.filter { ($0.size.known ?? 0) > 0 }.prefix(4)
        if !measured.isEmpty {
            let parts = measured.map { g in
                "\(g.title) \(AskTools.size(g.size.known ?? 0))\(g.size.isPartial ? " or more" : "") (\(advice(g.next)))"
            }
            out.append("On this Mac the biggest parts are: " + parts.joined(separator: "; ") + ".")
        }
        let rest = r.rest.filter { ($0.size.known ?? 0) > 0 }.prefix(3)
        if !rest.isEmpty {
            let parts = rest.map { "\($0.title) \(AskTools.size($0.size.known ?? 0))" }
            out.append("The rest of the disk is mostly " + parts.joined(separator: ", ") + ".")
        }
        if r.unreadableFolders > 0 {
            out.append(
                "\(r.unreadableFolders) folders could not be read fully; Full Disk Access for LightMac "
                    + "in System Settings opens most of them.")
        }
        if let snaps = r.groups.first(where: { $0.kind == .snapshots }), case .unreadable(let why) = snaps.size {
            out.append("\(snaps.title): \(why).")
        }
        if let v = r.volume, v.purgeable > 0 {
            out.append("\(AskTools.size(v.purgeable)) is purgeable: macOS frees it by itself when it needs the space.")
        }
        if !r.complete {
            out.append("The rest of the disk is still being measured; Analyze > System Data shows it when done.")
        } else if let rest = r.notExplained, rest > 0 {
            // Ask cannot tell whether Full Disk Access is on, so the access part is said as on the screen without it.
            out.append("\(AskTools.size(rest)) is not explained yet. \(SpaceWords.remainder(r, fullDiskAccess: false))")
        }
        return out.joined(separator: " ")
    }

    static func advice(_ next: SpaceNext) -> String {
        switch next {
        case .clean: "Clean handles these"
        case .uninstall: "removed with their apps"
        case .manual: "you remove these yourself"
        case .yourData: "your files, left alone"
        }
    }
}
