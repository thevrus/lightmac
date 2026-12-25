// The answer to "give me a full checkup": every list Ask already knows, in one place, in the order a
// person would act on it. Written by code from the last scan, the Trash measure, the startup list and
// one live read of power and disk. It never scans, ticks, moves or empties anything itself: the scan
// section points at Clean, where the one button is.
import Foundation

enum CheckupAnswer {
    static func answer(_ context: AskContext) async -> AskAnswer {
        let tools = AskTools(context)
        var parts: [String] = []
        var next: AskNextStep?

        if context.report != nil {
            let safe = tools.total(.safe)
            if safe.count > 0 {
                parts.append("\(AskTools.size(safe.bytes)) is safe to clean: it goes to the Trash, and you can undo.")
                next = .clean
            } else {
                parts.append("Nothing in the last scan is safe to clean right now.")
            }
            let decide = tools.total(.needsDecision)
            if decide.count > 0 {
                parts.append(
                    "\(AskTools.size(decide.bytes)) in \(decide.count) \(decide.count == 1 ? "item" : "items") needs your decision.")
            }
        } else {
            parts.append("No scan yet, so I can't say what is safe to delete. Scan first, then ask for a checkup again.")
        }

        if let trash = await context.trash?(), trash.bytes > 0 {
            parts.append(
                trash.undoable > 0
                    ? "Trash: \(AskTools.size(trash.bytes)), \(AskTools.size(trash.undoable)) of it moved by LightMac and still undoable."
                    : "Trash: \(AskTools.size(trash.bytes)). Empty it in Finder to get that space back.")
        }

        if let startup = await context.startup?() {
            let rows = StartupList(startup).rows
            if rows.isEmpty {
                parts.append("Starts with your Mac: nothing outside Apple's own, as far as LightMac can read.")
            } else {
                let shown = rows.prefix(4).map(\.name)
                let names = (rows.count > 4 ? shown + ["\(rows.count - 4) more"] : Array(shown)).formatted(.list(type: .and))
                parts.append("Starts with your Mac: \(names).")
            }
            if startup.leftovers > 0 {
                parts.append(
                    "Left by removed apps: \(startup.leftovers) startup \(startup.leftovers == 1 ? "item" : "items") whose app is gone.")
            }
        }

        if let facts = context.facts {
            async let power = facts.power()
            async let system = facts.systemState()
            let (live, disk) = await (power, system)
            if let battery = live.battery {
                var bits: [String] = []
                if let charge = battery.chargePercent { bits.append("Battery: \(charge)%") }
                if let health = battery.healthPercent { bits.append("health \(health)%") }
                if let cycles = battery.cycles { bits.append("\(cycles) cycles") }
                if !bits.isEmpty { parts.append(bits.joined(separator: ", ") + ".") }
            }
            if let blockers = live.blockers, !blockers.isEmpty {
                parts.append("Keeping your Mac awake: " + blockers.prefix(3).map(\.process).joined(separator: ", ") + ".")
            }
            if let accessories = await context.accessories?(), !accessories.filter(\.low).isEmpty {
                parts.append(
                    "Accessories needing a charge: "
                        + accessories.filter(\.low).map { "\($0.displayName) \($0.percent)%" }.joined(separator: ", ") + ".")
            }
            if let free = disk.diskFree, let total = disk.diskTotal, total > 0 {
                parts.append("Disk: \(AskTools.size(free)) free of \(AskTools.size(total)).")
            }
        }

        if parts.isEmpty {
            parts.append("I could not read anything for a checkup yet. Scan first, then ask again.")
        }
        // The first finding leads, the rest are rows under it: one line each, read at a glance.
        let text = ActivityAnswer.compose(parts[0], Array(parts.dropFirst()), [], limit: parts.count)
        return AskAnswer(text: text, items: [], source: .rules, next: next)
    }
}
