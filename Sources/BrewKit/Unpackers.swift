import Foundation

/// What Homebrew installs, unasked, to open a cask's download. A cask's `depends_on` never lists it: Homebrew picks an
/// unpacker for the file it downloaded, and installs what that unpacker needs before it installs the cask.
public enum UnpackNeed: Sendable, Hashable {
    case formula(String)
    case cask(String)
}

/// What is read of a downloaded file to tell which unpacker Homebrew picks for it. A question to a system tool answers
/// nil when the tool did not finish in time: then nothing is known of the file, and nothing is installed from it.
public struct DownloadedFile: Sendable {
    public var name: String
    /// Its first 262 bytes (`UnpackStrategy::Path#magic_number`); none for a folder.
    public var head: Data
    /// `tar --list --file` works on it and names something.
    public var listsAsTar: @Sendable () -> Bool?
    /// `hdiutil imageinfo -format` works on it.
    public var isDiskImage: @Sendable () -> Bool?
    /// What `file -b` calls it.
    public var fileType: @Sendable () -> String?

    public init(
        name: String, head: Data, listsAsTar: @escaping @Sendable () -> Bool? = { false },
        isDiskImage: @escaping @Sendable () -> Bool? = { false }, fileType: @escaping @Sendable () -> String? = { "" }
    ) {
        (self.name, self.head, self.listsAsTar, self.isDiskImage, self.fileType) = (name, head, listsAsTar, isDiskImage, fileType)
    }

    /// The file at `path`, asked with the same system tools Homebrew uses. Nil when it cannot be read. `timeout`: how
    /// long each tool gets, in seconds. Listing a tar unpacks all of it, so a large one takes a while; one that takes
    /// longer than this is not installed.
    public init?(path: String, timeout: TimeInterval = 120) {
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isFolder) else { return nil }
        var head = Data()
        if !isFolder.boolValue {
            guard let file = FileHandle(forReadingAtPath: path) else { return nil }
            defer { try? file.close() }
            head = (try? file.read(upToCount: 262)) ?? Data()
        }
        // Homebrew's own tests: the tool succeeds and prints something (unpack_strategy/tar.rb, dmg.rb).
        let works: @Sendable (String, [String]) -> Bool? = { tool, arguments in
            Self.run(tool, arguments, timeout: timeout).map { $0.status == 0 && !$0.head.isEmpty }
        }
        self.init(
            name: (path as NSString).lastPathComponent, head: head,
            listsAsTar: { works("/usr/bin/tar", ["--list", "--file", path]) },
            isDiskImage: { works("/usr/bin/hdiutil", ["imageinfo", "-format", path]) },
            fileType: {
                Self.run("/usr/bin/file", ["-b", path], timeout: timeout).map {
                    $0.status == 0 ? String(decoding: $0.head, as: UTF8.self) : ""
                }
            })
    }

    /// Runs a system tool and returns how it ended with the first `keep` bytes it printed. The rest is read and thrown
    /// away as it comes, so a list of a million files neither fills memory nor blocks the tool. Nil when it could not
    /// be started or was not done after `timeout` seconds; it is killed then.
    static func run(_ tool: String, _ arguments: [String], timeout: TimeInterval, keep: Int = 4096) -> (status: Int32, head: Data)? {
        let p = Process(), pipe = Pipe(), kept = Kept(), ended = DispatchSemaphore(value: 0)
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = arguments
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let until = Date().addingTimeInterval(timeout), output = pipe.fileHandleForReading
        DispatchQueue.global().async {
            while let chunk = try? output.read(upToCount: 1 << 16), !chunk.isEmpty { kept.add(chunk, upTo: keep) }
            ended.signal()
        }
        // The output ends when the tool closes it; the tool itself may take a moment more to exit.
        var done = ended.wait(timeout: .now() + timeout) == .success
        while done, p.isRunning {
            if Date() > until { done = false } else { usleep(5_000) }
        }
        guard done else {
            kill(p.processIdentifier, SIGKILL)
            p.waitUntilExit()
            return nil
        }
        return (p.terminationStatus, kept.data)
    }

    private final class Kept: @unchecked Sendable {
        private let lock = NSLock()
        private var bytes = Data()
        func add(_ chunk: Data, upTo keep: Int) {
            lock.withLock { if bytes.count < keep { bytes.append(chunk.prefix(keep - bytes.count)) } }
        }
        var data: Data { lock.withLock { bytes } }
    }

    func starts(_ bytes: [UInt8], at offset: Int = 0) -> Bool {
        head.count >= offset + bytes.count && Array(head.dropFirst(offset).prefix(bytes.count)) == bytes
    }
    func starts(_ text: String, at offset: Int = 0) -> Bool { starts(Array(text.utf8), at: offset) }
    func holds(_ bytes: [UInt8]) -> Bool { head.range(of: Data(bytes)) != nil }
}

/// One of Homebrew's unpack strategies: its class name, the file endings it claims, how it knows a file by its first
/// bytes, and what Homebrew installs before using it.
public struct Unpacker: Sendable {
    public var name: String
    var extensions: [String]
    public var need: UnpackNeed?
    /// Nil: a system tool that had to be asked gave no answer.
    var knows: @Sendable (DownloadedFile) -> Bool?

    init(
        _ name: String, _ extensions: [String] = [], need: UnpackNeed? = nil,
        knows: @escaping @Sendable (DownloadedFile) -> Bool? = { _ in false }
    ) {
        (self.name, self.extensions, self.need, self.knows) = (name, extensions, need, knows)
    }
}

/// Homebrew's table of unpackers, as read at Homebrew/brew 9e3fd9862107e439bf3ea5d6e41f461fb2aa81c4:
/// `Library/Homebrew/unpack_strategy.rb` (the order, `from_type`, `from_extension`, `detect`), `unpack_strategy/*.rb`
/// (each one's `extensions`, `can_extract?` and `dependencies`), `cask/download.rb:96` (a cask's download is detected
/// by its declared `container type`, else by its first bytes, else by its file ending) and `cask/installer.rb:453`
/// (those `dependencies` are installed with the cask, and count as forbidden when their tap is, installed or not).
///
/// Where this reads less exactly than Homebrew, it errs to the side of "needs a tool": a strategy that installs nothing
/// may be missed here, one that installs something never is.
public enum Unpackers {
    private static let xz: @Sendable (DownloadedFile) -> Bool = { $0.starts([0xFD, 0x37, 0x7A, 0x58, 0x5A, 0x00]) }
    private static let zstd: @Sendable (DownloadedFile) -> Bool = { $0.holds([0x28, 0xB5, 0x2F, 0xFD]) }
    private static let bzip2: @Sendable (DownloadedFile) -> Bool = { $0.starts("BZh") }
    private static let gzip: @Sendable (DownloadedFile) -> Bool = { $0.starts([0x1F, 0x8B]) }
    private static let lzip: @Sendable (DownloadedFile) -> Bool = { $0.starts("LZIP") }
    private static let windows: @Sendable (DownloadedFile) -> Bool = { $0.starts("MZ") }

    static let tarEndings = [
        ".tar", ".tbz", ".tbz2", ".tar.bz2", ".tgz", ".tar.gz", ".tlzma", ".tar.lzma", ".txz", ".tar.xz", ".tar.zst", ".crate",
    ]

    /// In Homebrew's order (`UnpackStrategy.strategies`): the first one that knows a file gets it.
    static let ordered: [Unpacker] = [
        // Homebrew also lists a gzip file to see whether it is a tar; Tar and Gzip both install nothing, so that is
        // not asked here.
        Unpacker("Tar", tarEndings) { f in
            if f.starts("ustar", at: 257) { return true }
            return [bzip2, lzip, xz, zstd].contains { $0(f) } ? f.listsAsTar() : false
        },
        Unpacker("Pax", [".pax"]),
        Unpacker("Gzip", [".gz"], knows: gzip),
        Unpacker("Dmg", [".dmg"]) { $0.isDiskImage() },
        Unpacker("Lzma", [".lzma"], need: .formula("xz")) { $0.starts([0x5D, 0x00, 0x00, 0x80, 0x00]) },
        Unpacker("Xz", [".xz"], need: .formula("xz"), knows: xz),
        Unpacker("Zstd", [".zst"], need: .formula("zstd"), knows: zstd),
        Unpacker("Lzip", [".lz"], need: .formula("lzip"), knows: lzip),
        // Homebrew wants the type's name 59 bytes in; anywhere in the first bytes counts here.
        Unpacker("Air", [".air"], need: .cask("adobe-air")) {
            $0.holds(Array("application/vnd.adobe.air-application-installer-package+zip".utf8))
        },
        // Jar, LuaRock and MicrosoftOfficeXml are zip files Homebrew leaves as they are: Zip speaks for all four.
        Unpacker("Jar", [".apk", ".jar"]),
        Unpacker("LuaRock", [".rock"]),
        Unpacker("MicrosoftOfficeXml", [".doc", ".docx", ".ppt", ".pptx", ".xls", ".xlsx"]),
        Unpacker("Zip", [".zip"]) { $0.starts([0x50, 0x4B, 0x03, 0x04]) || $0.starts([0x50, 0x4B, 0x05, 0x06]) },
        // `.mkpg` is Homebrew's own spelling. A flat package is a xar file: Xar speaks for both.
        Unpacker("Pkg", [".pkg", ".mkpg"]),
        Unpacker("Xar", [".xar"]) { $0.starts("xar!") },
        Unpacker("Ttf", [".ttc", ".ttf"]) { $0.starts([0x00, 0x01, 0x00, 0x00, 0x00]) || $0.starts("ttcf") },
        Unpacker("Otf", [".otf"]) { $0.starts("OTTO") },
        Unpacker("Git"), Unpacker("Mercurial"), Unpacker("Subversion"), Unpacker("Cvs"),
        Unpacker("SelfExtractingExecutable", need: .formula("unar")) { f in
            windows(f) ? f.fileType().map { $0.contains("self-extracting archive") } : false
        },
        Unpacker("Cab", [".cab"], need: .formula("cabextract")) { $0.starts("MSCF") },
        Unpacker("Executable", [".sh", ".bash"]) { f in
            // `#!` and a program's name after it.
            windows(f) || (f.starts("#!") && f.head.dropFirst(2).contains { !" \t\r\n\u{0B}\u{0C}".utf8.contains($0) })
        },
        Unpacker("Bzip2", [".bz2"], need: .formula("bzip2"), knows: bzip2),
        Unpacker("Fossil"), Unpacker("Bazaar"),
        Unpacker("Compress", [".Z"]) { $0.starts([0x1F, 0x9D]) },
        Unpacker("P7Zip", [".7z"], need: .formula("p7zip")) { $0.starts([0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C]) },
        Unpacker("Sit", [".sit"], need: .formula("unar")) { $0.starts("StuffIt") },
        Unpacker("Rar", [".rar"], need: .formula("libarchive")) { $0.starts("Rar!") },
        // Homebrew lists eleven methods (`-lh5-`, `-lzs-`, …); any `-lh` or `-lz` there counts here.
        Unpacker("Lha", [".lha", ".lzh"], need: .formula("lha")) { $0.starts("-lh", at: 2) || $0.starts("-lz", at: 2) },
    ]

    /// The file as it is: what Homebrew falls back to.
    static let uncompressed = Unpacker("Uncompressed")
    /// Every strategy a cask's `container type:` can name (`UnpackStrategy.from_type`).
    static let all = ordered + [uncompressed, Unpacker("Directory"), Unpacker("GenericUnar", need: .formula("unar"))]

    /// `UnpackStrategy.from_type`: `:seven_zip` → P7Zip, `:naked` → Uncompressed. Nil for a type this table does not have.
    public static func named(_ type: String) -> Unpacker? {
        let aliases = ["naked": "uncompressed", "nounzip": "uncompressed", "seven_zip": "p7zip"]
        let key = (aliases[type] ?? type).replacingOccurrences(of: "_", with: "").lowercased()
        return all.first { $0.name.lowercased() == key }
    }

    /// `UnpackStrategy.from_extension` on a file name's last ending. Letter case is not told apart here.
    static func byEnding(_ name: String) -> Unpacker? {
        let ending = (name as NSString).pathExtension.lowercased()
        guard !ending.isEmpty else { return nil }
        return all.first { $0.extensions.contains { $0.lowercased() == "." + ending } }
    }

    /// `UnpackStrategy.detect` for a file Homebrew downloaded, with no declared type: by its first bytes, then by its
    /// name, else left as it is. Nil when a system tool that had to be asked gave no answer in time.
    public static func detect(_ file: DownloadedFile) -> Unpacker? {
        for unpacker in ordered {
            guard let knows = unpacker.knows(file) else { return nil }
            if knows { return unpacker }
        }
        return byEnding(file.name) ?? uncompressed
    }

    /// What a cask's catalog entry says of its download, before anything is downloaded: the declared `container type`,
    /// else the URL's ending. Nil for a declared type this table does not have. The URL is only a forecast: the bytes
    /// decide, and are read once Homebrew has them (`CaskOnly`).
    public static func declared(type: String?, url: String?) -> Unpacker? {
        if let type { return named(type) }
        let name = url.flatMap { URL(string: $0) }?.lastPathComponent ?? ""
        if tarEndings.contains(where: name.lowercased().hasSuffix) { return ordered[0] }
        return byEnding(name) ?? uncompressed
    }
}
