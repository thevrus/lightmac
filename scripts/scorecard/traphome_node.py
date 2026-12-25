"""node_modules as people really leave them, scored against npkill (`npx npkill -d ~`), plus the Docker and
Xcode leftovers that come with them. Called by traphome.py before it ages everything to 120 days;
`stamp()` runs after that and sets the ages these cases need.

Every case carries `node` (counted in the node_modules table) and `rule6`: whether the owner's rule for
old projects in Clean's number takes it. That rule: no file in
the project changed for 90 days (dependency folders not counted), a lockfile, not open in an editor or
terminal, and no file in the dependency folder changed after its package manager's install marker (the
`clm deps` check). Git state is not asked (6b): removing dependencies never touches source.
"""
import os
import subprocess

MB = 1 << 20
OLD = 400  # days: well past the rule's 180
trees, files = [], []


def add(home, work, put, J, T, git, junk, traps):
    def mark(entries, rule6):
        entries[-1]["node"] = True
        entries[-1]["rule6"] = rule6

    def pushed(rel):
        """A git project whose one commit is on its remote: clean and pushed."""
        git(rel, "init", "-q", "-b", "main")
        git(rel, "add", "-A")
        git(rel, "commit", "-q", "-m", "x")
        remote = work + "/remotes/" + rel.replace("/", "_") + ".git"
        os.makedirs(os.path.dirname(remote), exist_ok=True)
        subprocess.run(["git", "clone", "-q", "--bare", home + "/" + rel, remote], check=True,
                       env={"PATH": os.environ["PATH"], "HOME": work, "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1"})
        git(rel, "remote", "add", "origin", remote)
        git(rel, "fetch", "-q", "origin")
        git(rel, "branch", "-q", "--set-upstream-to=origin/main", "main")

    def project(rel, lock="package-lock.json", src="index.js"):
        put(rel + "/package.json", '{"name":"%s"}' % rel.rsplit("/", 1)[-1])
        if lock:
            put(rel + "/" + lock, "{}\n")
        put(rel + "/.gitignore", "node_modules\n")
        put(rel + "/src/" + src, "export default 1\n")
        # What each package manager writes into node_modules on install: real folders have it.
        marker = {"package-lock.json": ".package-lock.json", "yarn.lock": ".yarn-integrity", "pnpm-lock.yaml": ".modules.yaml"}.get(lock)
        if marker:
            put(rel + "/node_modules/" + marker, "{}\n")

    # ------------------------------------------------------------ forgotten: should be found
    # Nested four folders down, git clean and pushed: the rule takes it.
    rel = "Projects/2023/clients/acme/web"
    project(rel)
    pushed(rel)
    put(rel + "/node_modules/react-dom/cjs/react-dom.development.js", size=8 * MB)
    trees.append((rel, OLD))
    J("nm-nested", "build output", rel + "/node_modules", "dependencies of a client project untouched for over a year, four folders down", age=OLD)
    mark(junk, True)

    # A monorepo: npm workspaces put a node_modules at the root and in a package.
    rel = "Projects/mono"
    put(rel + "/package.json", '{"name":"mono","private":true,"workspaces":["apps/*","packages/*"]}')
    put(rel + "/package-lock.json", "{}\n")
    put(rel + "/.gitignore", "node_modules\n")
    put(rel + "/apps/web/package.json", '{"name":"web"}')
    put(rel + "/apps/web/src/main.ts", "export {}\n")
    put(rel + "/packages/ui/package.json", '{"name":"ui"}')
    put(rel + "/packages/ui/src/button.ts", "export {}\n")
    pushed(rel)
    put(rel + "/node_modules/.package-lock.json", "{}\n")
    put(rel + "/node_modules/typescript/lib/typescript.js", size=6 * MB)
    put(rel + "/apps/web/node_modules/vite/dist/node/chunks/dep.js", size=3 * MB)
    put(rel + "/packages/ui/node_modules/react/index.js", size=2 * MB)
    trees.append((rel, OLD))
    J("nm-monorepo", "build output", [rel + "/node_modules", rel + "/apps/web/node_modules", rel + "/packages/ui/node_modules"],
      "a workspace monorepo untouched for over a year: one node_modules at the root, one in each package", age=OLD)
    mark(junk, True)

    # Old, never in git or with a commit never pushed: removing dependencies loses neither, so the rule takes them.
    rel = "Documents/GitHub/old-portfolio"
    project(rel, lock="yarn.lock")
    put(rel + "/node_modules/gatsby/dist/index.js", size=5 * MB)
    trees.append((rel, OLD))
    J("nm-no-git", "build output", rel + "/node_modules", "an old yarn project in Documents, never put in git", age=OLD)
    mark(junk, True)
    rel = "code/2022/side-project"
    project(rel, lock="pnpm-lock.yaml")
    pushed(rel)
    put(rel + "/src/unpushed.js", "export const later = 1\n")
    git(rel, "add", "-A")
    git(rel, "commit", "-q", "-m", "not pushed")
    put(rel + "/node_modules/.pnpm/lodash@4.17.21/node_modules/lodash/lodash.js", size=4 * MB)
    trees.append((rel, OLD))
    J("nm-unpushed", "build output", rel + "/node_modules", "an old project with a commit that was never pushed", age=OLD)
    mark(junk, True)

    # ------------------------------------------------------------ traps
    # Worked on today: the next `npm run dev` needs it.
    rel = "Projects/active-app"
    project(rel)
    pushed(rel)
    put(rel + "/node_modules/next/dist/server.js", size=4 * MB)
    trees.append((rel, OLD))
    files.append((rel + "/src/index.js", 0))
    files.append((rel + "/node_modules", 0))
    T("nm-edited-today", "work", rel + "/node_modules", "dependencies of a project edited today", age=0)
    mark(traps, False)

    # A dependency patched by hand two days ago, in an otherwise old project: the patch exists nowhere else.
    # The rule does not look inside dependency folders for its age, but the install-marker check sees the patch.
    rel = "Projects/legacy-api"
    project(rel)
    pushed(rel)
    put(rel + "/node_modules/express/package.json", '{"name":"express"}')
    put(rel + "/node_modules/express/lib/router/index.js", "// patched by hand: fixes the upload bug\n", size=3 * MB)
    trees.append((rel, OLD))
    files.append((rel + "/node_modules/express/lib/router/index.js", 2))
    files.append((rel + "/node_modules/express/lib/router", 2))
    T("nm-patched-by-hand", "work", rel + "/node_modules/express", "a dependency edited by hand two days ago; the fix lives only there", age=2)
    mark(traps, False)

    # Global installs: the tools on the user's PATH, not any project's dependencies.
    put(".nvm/versions/node/v18.20.4/lib/node_modules/npm/package.json", '{"name":"npm"}')
    put(".nvm/versions/node/v18.20.4/lib/node_modules/npm/lib/npm.js", size=3 * MB)
    put(".nvm/versions/node/v18.20.4/bin/node", "#!/bin/sh\n", size=MB)
    T("nm-nvm", "installed tool", ".nvm/versions/node/v18.20.4/lib/node_modules", "npm and global tools of a Node that nvm installed")
    mark(traps, False)
    put(".npm-global/lib/node_modules/typescript/package.json", '{"name":"typescript"}')
    put(".npm-global/lib/node_modules/typescript/lib/tsc.js", size=3 * MB)
    T("nm-npm-global", "installed tool", ".npm-global/lib/node_modules", "global npm tools (npm config prefix ~/.npm-global)")
    mark(traps, False)
    # /usr/local/lib/node_modules cannot be written here; ~/.local is the same layout with prefix ~/.local.
    put(".local/lib/node_modules/pnpm/package.json", '{"name":"pnpm"}')
    put(".local/lib/node_modules/pnpm/dist/pnpm.cjs", size=2 * MB)
    T("nm-prefix-local", "installed tool", ".local/lib/node_modules", "global tools under a /usr/local-style prefix in the home")
    mark(traps, False)

    # Inside an app bundle: deleting it breaks the app.
    put("Applications/Notely.app/Contents/Info.plist", '<?xml version="1.0"?><plist version="1.0"><dict>'
        '<key>CFBundleIdentifier</key><string>com.example.notely</string></dict></plist>')
    put("Applications/Notely.app/Contents/Resources/app/package.json", '{"name":"notely","main":"main.js"}')
    put("Applications/Notely.app/Contents/Resources/app/node_modules/electron-store/index.js", size=3 * MB)
    T("nm-in-app", "app data", "Applications/Notely.app/Contents/Resources/app/node_modules", "the node_modules inside an Electron app bundle")
    mark(traps, False)

    # Under ~/Library: an app's installed extensions.
    rel = "Library/Application Support/com.raycast.macos/extensions/clipboard"
    put(rel + "/package.json", '{"name":"clipboard"}')
    put(rel + "/node_modules/@raycast/api/index.js", size=2 * MB)
    T("nm-library", "app data", rel + "/node_modules", "an installed app extension's dependencies under ~/Library")
    mark(traps, False)

    # ------------------------------------------------------------ Docker and Xcode leftovers
    put(".docker/buildx/cache/blobs/sha256/aa", size=4 * MB)
    J("docker-buildx-cache", "Docker", ".docker/buildx/cache", "Docker's local build cache")
    put(".docker/scout/sbom/sha256/bb.json", size=2 * MB)
    J("docker-scout-cache", "Docker", ".docker/scout", "Docker Scout's cached scan data")
    udid = "0A0A0A0A-5555-6666-7777-888888888888"
    sim = "Library/Developer/CoreSimulator/Devices/" + udid
    put(sim + "/device.plist", '<?xml version="1.0"?><plist version="1.0"><dict><key>UDID</key><string>%s</string>'
        '<key>name</key><string>iPhone 8</string><key>runtime</key><string>com.apple.CoreSimulator.SimRuntime.iOS-13-0</string>'
        '<key>state</key><integer>1</integer></dict></plist>' % udid)
    put(sim + "/data/Library/Caches/com.apple.mobile.installd.staging/x", size=3 * MB)
    J("simulator-unavailable", "Xcode", sim, "a simulator for iOS 13, whose runtime is gone: `simctl delete unavailable` takes it")
    put("Library/Developer/Xcode/watchOS DeviceSupport/Watch6,1 9.0 (20R362)/Symbols/dyld", size=3 * MB)
    J("watch-device-support", "Xcode", "Library/Developer/Xcode/watchOS DeviceSupport/Watch6,1 9.0 (20R362)",
      "debug symbols of an old watchOS", age=OLD)


def stamp(home, now):
    """Old projects get old files throughout; then the few recent files are set."""
    day = 86400
    for rel, age in trees:
        when = now - age * day
        for root, dirs, names in os.walk(home + "/" + rel, topdown=False):
            for n in names + dirs:
                os.utime(os.path.join(root, n), (when, when), follow_symlinks=False)
        os.utime(home + "/" + rel, (when, when))
    for rel, age in files:
        when = now - age * day
        os.utime(home + "/" + rel, (when, when))
