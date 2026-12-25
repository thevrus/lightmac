// The one build folder Cargo uses for every Rust project when the user sets one: `CARGO_TARGET_DIR`, then
// `CARGO_BUILD_TARGET_DIR`, then `build.target-dir` in Cargo's own config, the order Cargo reads them in. It is offered
// whole, always `review`: every project that builds into it starts its next build from scratch.
//
// Reading launchd's environment for an app started from the Dock, refusing a relative path or a `..` step, checking
// Cargo's CACHEDIR.TAG line and refusing a folder with anything at its top that Cargo does not write follow
// jithin-sabu/purge-app purge/Services/CargoTargetDirScanPolicy.swift @ 6e0d910d (MIT, Copyright (c) 2026 Jithin Sabu).
// Written again here, no code copied.
import Foundation
import TOMLDecoder

extension Providers {
    /// The first line of the cache directory tag standard, which Cargo writes at the top of its target folder.
    static let cacheDirSignature = "Signature: 8a477f597d28d172789f06886806bc55"

    /// The shared target folder, whenever one is set and sits in home: never one click. Only Cargo's output, read in
    /// full (`acceptsCargoTarget`), is offered for review; anything else is kept (`protected`), so another rule that
    /// finds the same folder by its shape (`rust.target-custom`) cannot offer it either. `env` answers a variable's
    /// value (the process's, then launchd's); isolated it answers nothing, so only Cargo's config in `home` is read.
    static func cargoTargetDir(_ rule: Rule, home: String, env: (String) -> String?) -> [Scanner.Candidate] {
        guard let root = configuredCargoTargetDir(home: home, env: env), isPlainFolder(root, home: home) else { return [] }
        let shown = "~" + root.dropFirst(home.count)
        let every = "Cargo builds every Rust project here: each one starts its next build from scratch"
        let v =
            acceptsCargoTarget(root)
            ? Verdict(floor: .review, label: "Shared Rust build folder (\(shown))", reasons: [every])
            : Verdict(
                floor: .protected, label: "Shared Rust build folder (\(shown))",
                reasons: ["Cargo's build folder, but it holds files Cargo does not write: kept", every])
        return [Scanner.Candidate(path: root, rule: rule, fromEach: false, verdict: v)]
    }

    /// The live answer for `env`: the process's environment, then `launchctl getenv` (an app opened from the Dock
    /// never sees a shell profile's variables). Empty is taken as unset. launchd is asked only on a Mac with Cargo's
    /// or rustup's folder in `home`, so a scan on a Mac without Rust starts no process.
    static func cargoEnvironment(runner: CommandRunner, home: String) -> (String) -> String? {
        let askLaunchd = Paths.isDir(home + "/.cargo") || Paths.isDir(home + "/.rustup")
        return { name in
            if let v = ProcessInfo.processInfo.environment[name], !v.isEmpty { return v }
            guard askLaunchd, let r = runner.run(["launchctl", "getenv", name], 2), r.status == 0 else { return nil }
            let v = r.output.trimmingCharacters(in: .newlines)
            return v.isEmpty ? nil : v
        }
    }

    /// Where Cargo builds every project, or nil when it uses each project's own `target` or the setting cannot be
    /// read for sure. A variable that is set wins even when it is unusable: Cargo would use it, so the config is
    /// not asked.
    static func configuredCargoTargetDir(home: String, env: (String) -> String?) -> String? {
        for name in ["CARGO_TARGET_DIR", "CARGO_BUILD_TARGET_DIR"] {
            if let v = env(name) { return plainAbsolute(v) }
        }
        let cargoHome: String
        if let v = env("CARGO_HOME") {
            guard let p = plainAbsolute(v) else { return nil }
            cargoHome = p
        } else {
            cargoHome = home + "/.cargo"
        }
        // Cargo prefers the old name when both are there.
        // An `include` can set it from another file, which is not read here.
        guard let file = [cargoHome + "/config", cargoHome + "/config.toml"].first(where: Paths.exists),
            let text = regularFileText(file), let doc = try? TOMLTable(source: text), !doc.keys.contains("include"),
            let v = try? doc.table(forKey: "build").string(forKey: "target-dir")
        else { return nil }
        return plainAbsolute(v)
    }

    /// `p` when it is absolute with no `.` or `..` step and no control character, without a trailing slash. A
    /// relative path depends on the folder Cargo runs in, which is not known here.
    static func plainAbsolute(_ p: String) -> String? {
        guard p.hasPrefix("/"), !p.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7F }) else { return nil }
        let parts = p.split(separator: "/", omittingEmptySubsequences: true)
        guard !parts.isEmpty, !parts.contains(where: { $0 == "." || $0 == ".." }) else { return nil }
        return "/" + parts.joined(separator: "/")
    }

    /// The text of a regular file under 1 MiB, following a link as Cargo does; nil for a folder, a FIFO (a read could
    /// wait for ever), a file only in iCloud (reading would download it), or anything else. As `ToolConfigs.check`.
    private static func regularFileText(_ path: String) -> String? {
        Dataless.offline {
            var st = stat()
            guard stat(path, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG, st.st_size < 1 << 20,
                st.st_flags & (Dataless.flag | Dataless.testFlag) == 0
            else { return nil }
            return try? String(contentsOfFile: path, encoding: .utf8)
        }
    }

    /// Files Cargo (and Finder) leave at the top of a target folder.
    static let cargoTopFiles: Set<String> = [".rustc_info.json", "CACHEDIR.TAG", ".DS_Store"]
    /// Folders Cargo makes at the top besides profile and target-triple folders.
    static let cargoTopFolders: Set<String> = ["debug", "release", "doc", "package", "tmp", "cargo-timings"]

    /// A folder inside home, reached through no link, not in a cloud folder: the only places a candidate is made for.
    static func isPlainFolder(_ root: String, home: String) -> Bool {
        root.hasPrefix(home + "/") && Paths.real(root) == root && Paths.isDir(root) && !ExpansionConfig.isCloud(root, home: home)
    }

    /// Whether `root`, a plain folder (`isPlainFolder`), may be offered: Cargo's tag at its top and nothing there
    /// Cargo does not write. A project's own `target` set as the shared folder is shared all the same: its `review`
    /// floor outranks `rust.target`'s age call. Anything that cannot be read refuses it.
    static func acceptsCargoTarget(_ root: String) -> Bool {
        guard let tag = regularFileText(root + "/CACHEDIR.TAG"), tag.hasPrefix(cacheDirSignature + "\n"),
            tag.lowercased().contains("cargo")
        else { return false }
        guard let top = Dir.read(root) else { return false }
        for e in top {
            if e.isSymlink { return false }
            if e.isDir {
                let p = root + "/" + e.name
                guard cargoTopFolders.contains(e.name) || isCargoProfile(p) || isCargoTriple(p) else { return false }
            } else if !cargoTopFiles.contains(e.name) {
                return false
            }
        }
        return true
    }

    /// A profile folder (`debug`, `release`, a custom profile): Cargo's lock or fingerprints at its top.
    private static func isCargoProfile(_ p: String) -> Bool {
        Paths.exists(p + "/.cargo-lock") || Paths.isDir(p + "/.fingerprint")
    }

    /// A target-triple folder (`aarch64-apple-darwin`, `wasm32-unknown-unknown`): a dash in the name and at least
    /// one profile folder inside.
    private static func isCargoTriple(_ p: String) -> Bool {
        guard (p as NSString).lastPathComponent.contains("-"), let entries = Dir.read(p) else { return false }
        return entries.contains { $0.isDir && !$0.isSymlink && isCargoProfile(p + "/" + $0.name) }
    }
}
