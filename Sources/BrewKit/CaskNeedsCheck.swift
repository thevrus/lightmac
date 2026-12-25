import CleanKit
import Foundation

/// What Homebrew would install along with a cask, checked before `clm install` or `clm updates install` asks for it.
/// A formula is never one of them: brew would install, and may upgrade, a command line tool nobody was shown. A cask it
/// needs goes in the plan as an app of its own, with the same checks as one the user named.
///
/// This is the catalog's word, for a plan a person can read. It is not what keeps a formula off the Mac: Homebrew reads
/// its own copy of the catalog, and the download can be another kind of file than its name says. `CaskOnly` holds each
/// job to casks while it runs.
public struct CaskNeedsCheck {
    /// The catalog now: what each cask installs with it.
    public var targets: [String: CaskTarget]
    /// Casks Homebrew offers: not deprecated or disabled.
    public var offered: Set<String>
    public var installed: Set<String>

    public init(targets: [String: CaskTarget], offered: Set<String>, brew: Homebrew?) {
        (self.targets, self.offered, installed) = (targets, offered, brew?.installedCasks() ?? [])
    }

    public init(targets: [String: CaskTarget], offered: Set<String>, installed: Set<String>) {
        (self.targets, self.offered, self.installed) = (targets, offered, installed)
    }

    /// How many casks deep a need is followed. Homebrew's catalog goes two deep; a longer chain is refused, not cut.
    public static let depth = 12

    /// The casks installing `token` takes, the ones they need first and `token` last, without those already installed;
    /// or why it must not be asked for. `token` itself is checked even when installed, as an update needs.
    ///
    /// A cask that is already installed is not installed again, but what it needs is followed all the same: Homebrew
    /// walks the whole chain (`Utils::TopologicalHash.graph_package_dependencies`), installs what is missing anywhere in
    /// it, and with its command line tools forbidden fails on a tool anywhere in it, installed or not. A chain that
    /// comes back to itself is refused, as Homebrew refuses it.
    public func check(_ token: String) -> (order: [String], why: String?) {
        var order: [String] = [], cleared: Set<String> = []
        func visit(_ t: String, _ path: [String]) -> String? {
            guard !path.contains(t) else { return "\(t) needs itself, through \((path + [t]).joined(separator: " → "))." }
            if cleared.contains(t) { return nil }
            guard path.count < Self.depth else {
                return
                    "what it needs goes more than \(Self.depth) apps deep (\((path + [t]).joined(separator: " → "))), further than clm follows."
            }
            guard CaskToken.isValid(t) else { return "\"\(Shown.line(t))\" is not a cask name in Homebrew's catalog." }
            // One that is installed as something another needs is not installed again: only what it needs counts.
            let kept = !path.isEmpty && installed.contains(t)
            guard let target = targets[t], kept || offered.contains(t) else {
                return "\(t) is not in Homebrew's catalog, so what it needs is not known."
            }
            if !target.needs.formulae.isEmpty {
                let tools = target.needs.formulae.map(Shown.line).joined(separator: ", ")
                return "\(t) needs the command line tool \(tools) from Homebrew, which clm never installs or updates. "
                    + "Install that with Homebrew yourself, or install \(t) in Terminal with brew."
            }
            // The tool that opens its download, by what the catalog says of it. Installed or not: Homebrew runs with
            // its command line tools forbidden, and counts an installed one as forbidden too.
            if !kept, let tool = target.needs.unpackers.first { return CaskOnly.needsTool(t, tool) }
            // Its download is not opened again, so what the catalog says of its container does not count.
            let unknown = target.needs.unknown.filter { !(kept && $0.hasPrefix("container")) }
            if !unknown.isEmpty {
                return "\(t) needs something clm does not check (\(unknown.joined(separator: ", ")) in its catalog entry)."
            }
            for dep in target.needs.casks {
                if let why = visit(dep, path + [t]) { return "\(t) needs \(Shown.line(dep)). \(why)" }
            }
            if !installed.contains(t), !order.contains(t) { order.append(t) }
            cleared.insert(t)
            return nil
        }
        let why = visit(token, [])
        return (why == nil ? order : [], why)
    }
}

/// Text that came from a file name, a cask or an agent, made safe to show: one line, no hidden characters.
public enum Shown {
    public static func clean(_ text: String) -> String {
        text.unicodeScalars.map { scalar -> String in
            // Letters that draw nothing count as hidden too.
            if scalar.properties.isDefaultIgnorableCodePoint { return "\u{FFFD}" }
            return switch scalar.properties.generalCategory {
            case .control, .format, .lineSeparator, .paragraphSeparator, .privateUse, .unassigned, .surrogate: "\u{FFFD}"
            default: String(scalar)
            }
        }.joined()
    }

    /// Cut in the middle, for a message where the text is only an echo.
    public static func line(_ text: String) -> String {
        let clean = clean(text)
        return clean.count > 160 ? clean.prefix(80) + " … " + clean.suffix(70) : clean
    }
}
