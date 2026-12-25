import AppKit
import UniformTypeIdentifiers

/// The picture beside a file or folder in a list, from its path alone: nothing at the path is read. Only an app installed
/// where apps are (/Applications, /System/Applications, ~/Applications) shows its own icon; everything else shows the
/// plain picture of its kind. Reading a file's own icon can follow links, wake a network volume or an iCloud item, or
/// read into another app's container.
enum FileIcons {
    /// Where a picture comes from. Few kinds, so the cache stays small and never goes stale.
    enum Source: Hashable, Sendable {
        case app(String)
        case folder
        case kind(String)
        case document
    }

    /// `isFolder` when the caller knows it; else a path with no known ending is a folder (a cache, a container). `isApp`
    /// is asked only of an app's place among the app folders: true when it is a real bundle there, not a link.
    static func source(path: String, home: String, isFolder: Bool? = nil, isApp: (String) -> Bool) -> Source {
        let parts = components(path, home: home)
        let name = parts.last ?? ""
        let ending = (name as NSString).pathExtension.lowercased()
        if ending == "app", isInstalledApp(parts, home: components(home, home: home)) {
            let full = "/" + parts.joined(separator: "/")
            if isApp(full) { return .app(full) }
        }
        if isFolder == true { return .folder }
        // A name like com.apple.dt.Xcode has a dot but no known ending: a folder of data.
        guard !ending.isEmpty, let type = UTType(filenameExtension: ending), type.isDeclared else {
            return isFolder == false ? .document : .folder
        }
        return type.conforms(to: .directory) && !type.conforms(to: .package) ? .folder : .kind(ending)
    }

    /// The path's parts by its text: `~` is `home`, `//` and `.` go, `..` steps up. No link is followed.
    static func components(_ path: String, home: String) -> [String] {
        let full = path == "~" || path.hasPrefix("~/") ? home + path.dropFirst() : path
        var out: [String] = []
        for part in full.split(separator: "/", omittingEmptySubsequences: true) where part != "." {
            if part == ".." { _ = out.popLast() } else { out.append(String(part)) }
        }
        return out
    }

    private static func isInstalledApp(_ parts: [String], home: [String]) -> Bool {
        let folder = parts.dropLast().map { $0.lowercased() }
        return [["applications"], ["system", "applications"], home.map { $0.lowercased() } + ["applications"]].contains(folder)
    }

    /// Known already: drawn at once, with no empty frame first. An app in an app folder waits for its own icon, never the
    /// plain one; an app anywhere else is the plain picture of an app.
    @MainActor static func known(_ path: String, isFolder: Bool?) -> CGImage? {
        cache.object(forKey: key(asked(path, isFolder: isFolder)))
    }

    /// The picture a path would have if every app in an app folder were a real bundle: what `known` looks up, read from
    /// the text alone.
    private static func asked(_ path: String, isFolder: Bool?) -> Source {
        source(path: path, home: NSHomeDirectory(), isFolder: isFolder) { _ in true }
    }

    @MainActor static func load(_ path: String, isFolder: Bool?) async -> CGImage? {
        let home = NSHomeDirectory()
        // One look at the app folder, only for an app there: is it a bundle, not a link to somewhere else.
        let source = await Task.detached(priority: .userInitiated) {
            source(path: path, home: home, isFolder: isFolder, isApp: isRealBundle)
        }.value
        if let image = cache.object(forKey: key(source)) { return image }
        let image: CGImage?
        if case .app = source {
            image = await Task.detached(priority: .userInitiated) { draw(source) }.value
        } else {
            image = draw(source)
        }
        if let image {
            cache.setObject(image, forKey: key(source))
            // A link in an app folder shows the plain picture: `known` finds it under the place it was asked for.
            cache.setObject(image, forKey: key(asked(path, isFolder: isFolder)))
        }
        return image
    }

    private static func isRealBundle(_ path: String) -> Bool {
        guard let kind = try? FileManager.default.attributesOfItem(atPath: path)[.type] as? FileAttributeType else { return false }
        return kind == .typeDirectory
    }

    private static func key(_ source: Source) -> NSString {
        switch source {
        case .app(let path): "app:" + path as NSString
        case .folder: "folder"
        case .kind(let ending): "kind:" + ending as NSString
        case .document: "document"
        }
    }

    private static func draw(_ source: Source) -> CGImage? {
        let workspace = NSWorkspace.shared
        let image: NSImage =
            switch source {
            case .app(let path): workspace.icon(forFile: path)
            case .folder: workspace.icon(for: .folder)
            case .kind(let ending): workspace.icon(for: UTType(filenameExtension: ending) ?? .data)
            case .document: workspace.icon(for: .data)
            }
        // Twice the largest size a list draws, for a 2x screen.
        var rect = CGRect(x: 0, y: 0, width: 64, height: 64)
        return image.cgImage(forProposedRect: &rect, context: nil, hints: nil)
    }

    @MainActor private static let cache: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.countLimit = 300
        return cache
    }()
}
