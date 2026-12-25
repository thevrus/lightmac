import Darwin
import Foundation

/// Tells whether a command-line tool is installed: on `PATH`, in Homebrew's Cellar or Caskroom.
/// Tests swap in a fixed set; home-folder bins (`~/.cargo/bin`, nvm globals) are checked by the
/// finder itself, so fixtures exercise them.
public struct ToolLocator: Sendable {
    public var exists: @Sendable (String) -> Bool
    public init(_ exists: @escaping @Sendable (String) -> Bool) { self.exists = exists }

    public static func fixed(_ names: Set<String>) -> ToolLocator { ToolLocator { names.contains($0) } }

    public static let live = ToolLocator { name in
        if let p = LiveCommand.resolve(name) {
            // Apple's stubs in /usr/bin exist on every Mac and only offer an installer.
            if p == "/usr/bin/" + name {
                if ["java", "javac", "jar"].contains(name) { return hasJDK }
                if ["python3", "pip3", "swift", "swiftc", "lldb", "svn"].contains(name) { return LiveCommand.hasDeveloperTools }
            }
            return true
        }
        for prefix in Paths.homebrewPrefixes {
            for d in ["Cellar", "Caskroom"] where Paths.exists("\(prefix)/\(d)/\(name)") { return true }
        }
        return false
    }

    static var hasJDK: Bool {
        !(Dir.read("/Library/Java/JavaVirtualMachines") ?? []).filter { !$0.name.hasPrefix(".") }.isEmpty
    }
}

/// What owns a dotfile or a `~/Library` folder we know by name.
struct ToolHint: Sendable {
    var tool: String
    var commands: [String] = []
    var apps: [String] = []
    /// Paths inside the folder that mean the tool installed itself there (`~/.nvm/nvm.sh`).
    var markers: [String] = []
}

enum Hints {
    /// Dotfiles and folders of developer tools, by name without the leading dot. Hand-checked
    /// against each tool's docs; anything not listed is matched by name instead (`inferred`).
    static let byName: [String: ToolHint] = {
        var m: [String: ToolHint] = [:]
        func add(_ names: [String], _ h: ToolHint) { for n in names { m[n] = h } }
        add(["gradle"], ToolHint(tool: "gradle", commands: ["gradle", "java"], apps: ["com.google.android.studio"]))
        add(["m2"], ToolHint(tool: "maven", commands: ["mvn", "java"]))
        add(["ivy2", "sbt"], ToolHint(tool: "sbt", commands: ["sbt", "java"]))
        add(
            ["android", "emulator_console_auth_token"],
            ToolHint(tool: "Android SDK", commands: ["adb", "emulator"], apps: ["com.google.android.studio"]))
        add(["cargo"], ToolHint(tool: "cargo", commands: ["cargo", "rustup"], markers: ["bin/cargo"]))
        add(["rustup"], ToolHint(tool: "rustup", commands: ["rustup", "cargo"], markers: ["toolchains"]))
        add(["nvm"], ToolHint(tool: "nvm", markers: ["nvm.sh"]))
        add(["npm", "node-gyp", "node_repl_history", "electron-gyp", "npm-global"], ToolHint(tool: "node", commands: ["node", "npm"]))
        add(["yarn", "yarnrc", "yarnrc.yml"], ToolHint(tool: "yarn", commands: ["yarn", "node"]))
        add(["pnpm-store"], ToolHint(tool: "pnpm", commands: ["pnpm"]))
        add(["bun", "bunfig.toml"], ToolHint(tool: "bun", commands: ["bun"], markers: ["bin/bun"]))
        add(["deno"], ToolHint(tool: "deno", commands: ["deno"], markers: ["bin/deno"]))
        add(["volta"], ToolHint(tool: "volta", commands: ["volta"], markers: ["bin/volta"]))
        add(["pyenv"], ToolHint(tool: "pyenv", commands: ["pyenv"], markers: ["bin/pyenv", "libexec/pyenv"]))
        add(["rbenv"], ToolHint(tool: "rbenv", commands: ["rbenv"], markers: ["bin/rbenv", "libexec/rbenv"]))
        add(["rvm"], ToolHint(tool: "rvm", commands: ["rvm"], markers: ["bin/rvm"]))
        add(["sdkman"], ToolHint(tool: "sdkman", markers: ["bin/sdkman-init.sh"]))
        add(["asdf", "tool-versions"], ToolHint(tool: "asdf", commands: ["asdf", "mise"]))
        add(["mise"], ToolHint(tool: "mise", commands: ["mise"]))
        add(["gem", "gemrc", "bundle", "irbrc", "irb_history", "pry_history"], ToolHint(tool: "ruby", commands: ["ruby"]))
        add(
            ["python_history", "ipython", "jupyter", "matplotlib", "keras", "pip"],
            ToolHint(tool: "python", commands: ["python3", "python"]))
        add(["conda", "condarc", "anaconda", "miniconda3"], ToolHint(tool: "conda", commands: ["conda", "mamba", "micromamba"]))
        add(["poetry", "pypoetry"], ToolHint(tool: "poetry", commands: ["poetry"]))
        add(["uv"], ToolHint(tool: "uv", commands: ["uv"]))
        add(["go"], ToolHint(tool: "go", commands: ["go"], markers: ["bin/go"]))
        add(["dotnet", "nuget"], ToolHint(tool: "dotnet", commands: ["dotnet"]))
        add(["ghcup", "cabal", "stack"], ToolHint(tool: "haskell", commands: ["ghcup", "cabal", "stack", "ghc"], markers: ["bin/ghcup"]))
        add(["hex", "mix"], ToolHint(tool: "elixir", commands: ["mix", "elixir"]))
        add(
            ["pub-cache", "dartServer", "dart-tool", "flutter", "flutter-devtools"], ToolHint(tool: "dart", commands: ["dart", "flutter"]))
        add(["cocoapods"], ToolHint(tool: "cocoapods", commands: ["pod"]))
        add(["swiftpm"], ToolHint(tool: "swift", commands: ["swift"], apps: ["com.apple.dt.Xcode"]))
        add(["docker"], ToolHint(tool: "docker", commands: ["docker"], apps: ["com.docker.docker", "dev.kdrag0n.MacVirt"]))
        add(["colima"], ToolHint(tool: "colima", commands: ["colima"]))
        add(["orbstack"], ToolHint(tool: "orbstack", commands: ["orb"], apps: ["dev.kdrag0n.MacVirt"]))
        add(["lima"], ToolHint(tool: "lima", commands: ["limactl"]))
        add(["minikube"], ToolHint(tool: "minikube", commands: ["minikube"]))
        add(["vagrant.d"], ToolHint(tool: "vagrant", commands: ["vagrant"]))
        add(["terraform.d"], ToolHint(tool: "terraform", commands: ["terraform", "tofu"]))
        add(["pulumi"], ToolHint(tool: "pulumi", commands: ["pulumi"], markers: ["bin/pulumi"]))
        add(["ollama"], ToolHint(tool: "ollama", commands: ["ollama"], apps: ["com.electron.ollama", "Ollama"]))
        add(
            ["lmstudio", "lmstudio-home-pointer", "lm-studio"],
            ToolHint(tool: "LM Studio", commands: ["lms"], apps: ["ai.elementlabs.lmstudio", "LM Studio"]))
        add(["huggingface"], ToolHint(tool: "huggingface", commands: ["huggingface-cli", "hf", "python3"]))
        add(["torch", "whisper", "clip"], ToolHint(tool: "python", commands: ["python3", "python"]))
        add(
            ["vscode", "vscode-shared"],
            ToolHint(tool: "VS Code", commands: ["code"], apps: ["com.microsoft.VSCode", "com.microsoft.VSCodeInsiders"]))
        add(["vscode-oss", "vscode-oss-dev"], ToolHint(tool: "VSCodium", commands: ["codium"], apps: ["com.vscodium"]))
        add(["cursor"], ToolHint(tool: "Cursor", commands: ["cursor", "cursor-agent"], apps: ["com.todesktop.230313mzl4w4u92", "Cursor"]))
        add(["windsurf", "codeium"], ToolHint(tool: "Windsurf", commands: ["windsurf"], apps: ["com.exafunction.windsurf", "Windsurf"]))
        add(["claude", "claude.json"], ToolHint(tool: "claude", commands: ["claude"], apps: ["com.anthropic.claudefordesktop"]))
        add(["codex"], ToolHint(tool: "codex", commands: ["codex"], apps: ["com.openai.codex"]))
        add(["gemini"], ToolHint(tool: "gemini", commands: ["gemini"]))
        add(["copilot"], ToolHint(tool: "copilot", commands: ["copilot", "gh"]))
        add(["mozilla"], ToolHint(tool: "Firefox", apps: ["org.mozilla.firefox"]))
        add(["dropbox"], ToolHint(tool: "Dropbox", apps: ["com.getdropbox.dropbox"]))
        add(
            ["zshrc", "zshenv", "zprofile", "zlogin", "zlogout", "zcompdump", "oh-my-zsh", "zsh_history"],
            ToolHint(tool: "zsh", commands: ["zsh"]))
        add(["bashrc", "bash_profile", "profile", "inputrc", "bash_logout"], ToolHint(tool: "bash", commands: ["bash", "sh"]))
        add(["vimrc", "viminfo", "vim"], ToolHint(tool: "vim", commands: ["vim", "nvim"]))
        add(["lesshst", "less"], ToolHint(tool: "less", commands: ["less"]))
        add(["homebrew"], ToolHint(tool: "Homebrew", commands: ["brew"]))
        add(["configstore"], ToolHint(tool: "node", commands: ["node"]))
        add(["anthropic"], ToolHint(tool: "claude", commands: ["claude"], apps: ["com.anthropic.claudefordesktop"]))
        add(["Python"], ToolHint(tool: "python", commands: ["python3", "pip3"]))
        add(["Android"], ToolHint(tool: "Android SDK", commands: ["adb"], apps: ["com.google.android.studio"]))
        add(["Developer"], ToolHint(tool: "Xcode", commands: ["xcrun"], apps: ["com.apple.dt.Xcode"]))
        add(["org.swift.swiftpm"], ToolHint(tool: "swift", commands: ["swift"], apps: ["com.apple.dt.Xcode"]))
        return m
    }()

    /// Owner hints for a name we have no entry for: `.foorc` → `foo`, `.foo-cli` → `foo`.
    static func inferred(_ raw: String) -> ToolHint {
        var n = raw.hasPrefix(".") ? String(raw.dropFirst()) : raw
        for s in [".json.backup", ".json", ".toml", ".yaml", ".yml", ".sock", ".backup", "-home-pointer", "_history", "rc", "-cli"]
        where n.hasSuffix(s) && n.count > s.count + 1 {
            n = String(n.dropLast(s.count))
        }
        let first = n.split(whereSeparator: { "-_.".contains($0) }).first.map(String.init) ?? n
        let names = Array(Set([n, first, n.lowercased(), first.lowercased()]))
        return ToolHint(tool: first.lowercased(), commands: names, apps: names)
    }

    static func hint(for name: String) -> ToolHint? {
        let n = name.hasPrefix(".") ? String(name.dropFirst()) : name
        if let h = byName[n] { return h }
        // `.claude.json.tmp.123.abc`, `.zshrc.bak.17961` belong to whoever owns the stem.
        for stem in [".json", ".bak", ".tmp", ".backup", ".old"] {
            if let r = n.range(of: stem), r.lowerBound > n.startIndex, let h = byName[String(n[..<r.lowerBound])] { return h }
        }
        return nil
    }
}

/// Apps installed on this Mac, read from their Info.plist. A stand-in for stream D's matcher;
/// an app counts only when its bundle is on disk.
struct AppIndex: Sendable {
    var apps: [InstalledApp]
    init(_ apps: [InstalledApp]) { self.apps = apps }

    static func norm(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }

    /// The installed app a name or bundle ID points at: `Slack`, `com.tinyspeck.slackmacgap`,
    /// `com.tinyspeck.slackmacgap.ShipIt` (a helper under the app's ID).
    /// `vendor: false` leaves out the guess by vendor, where the name must be the app's own.
    func owner(of name: String, vendor: Bool = true) -> InstalledApp? {
        let n = Self.norm(name), lower = name.lowercased()
        guard n.count >= 3 else { return nil }
        let exact = apps.first { a in
            let b = a.bundleID.lowercased()
            return b == lower || lower.hasPrefix(b + ".") || Self.norm(a.name) == n
                || Self.norm(String(a.bundleID.split(separator: ".").last ?? "")) == n
        }
        if let exact { return exact }
        // A vendor folder (`~/Library/Google`, `~/.expo`) belongs to any installed app of that
        // vendor (`com.google.Chrome`, `dev.expo.orbit`).
        guard vendor, n.count >= 4, !Self.genericVendors.contains(n) else { return nil }
        return apps.first { a in
            let parts = a.bundleID.split(separator: ".")
            return parts.count >= 3 && Self.norm(String(parts[1])) == n
        }
    }

    /// Bundle ID vendors shared by unrelated apps: never a reason to keep a folder.
    static let genericVendors: Set<String> = ["apple", "github", "electron", "todesktop", "company", "example", "mycompany"]

    /// Reads `*.app` bundles in the usual folders (`~/Applications` only when isolated).
    static func scan(home: String, isolated: Bool) -> [InstalledApp] {
        var roots = [home + "/Applications"]
        if !isolated { roots += ["/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities"] }
        var out: [InstalledApp] = []
        for root in roots {
            for e in Dir.read(root) ?? [] {
                let p = root + "/" + e.name
                if e.name.hasSuffix(".app") {
                    if let a = app(at: p) { out.append(a) }
                } else if e.isDir && !e.name.hasPrefix(".") {
                    // One level of folders ("/Applications/Microsoft Office/…").
                    for s in Dir.read(p) ?? [] where s.name.hasSuffix(".app") {
                        if let a = app(at: p + "/" + s.name) { out.append(a) }
                    }
                }
            }
        }
        return out
    }

    static func app(at path: String) -> InstalledApp? {
        guard let plist = Plist.dictionary(at: path + "/Contents/Info.plist"),
            let id = plist["CFBundleIdentifier"] as? String
        else { return nil }
        let name = (plist["CFBundleName"] as? String) ?? ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        return InstalledApp(
            bundleID: id, name: name, path: path, version: plist["CFBundleShortVersionString"] as? String, bytes: 0, cask: nil)
    }
}
