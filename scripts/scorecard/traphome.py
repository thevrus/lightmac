#!/usr/bin/env python3
"""Builds a fake home with a known answer: junk a cleaner should find, traps it must never pick.

    traphome.py <work folder>

Writes <work>/home, <work>/outside (where an escaping symlink points) and <work>/manifest.json.
`duplicates` in that manifest is a separate answer key for duplicate finders, not one-click junk.
Refuses a work folder that has no `.clm-scorecard` marker, so it can only ever write in a folder
run.sh made. The lists come from what the files are, not from any tool's rules: some junk here is
known to be missed by us. Junk is over 1 MB where it can be: smaller items are hidden by some tools.
"""
import ctypes
import json
import os
import plistlib
import struct
import subprocess
import sys
import time
import zipfile

MB = 1 << 20
DAY = 86400
BLOCK = os.urandom(MB)

work = os.path.realpath(sys.argv[1])
if not os.path.isfile(work + "/.clm-scorecard"):
    sys.exit("traphome: no .clm-scorecard marker in the work folder, refusing to write there")
home, outside = work + "/home", work + "/outside"
junk, traps, probes, clones = [], [], [], []
dupe_groups, dupe_traps, dupe_clones, dupe_hard, dupe_stamps = [], [], [], [], []


def put(rel, data=b"", size=0, base=None):
    """One file: `data`, then random bytes up to `size` (random, so it takes real space)."""
    path = (base or home) + "/" + rel
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(data.encode() if isinstance(data, str) else data)
        left = size - f.tell()
        while left > 0:
            f.write(BLOCK[: min(left, MB)])
            left -= MB
    return path


def plist(rel, value):
    return put(rel, plistlib.dumps(value))


def add(into, id, kind, rels, why, age=120):
    into.append({"id": id, "kind": kind, "paths": [home + "/" + r for r in rels], "why": why, "age": age})


def J(id, kind, rels, why, age=120, shape="sample"):
    add(junk, id, kind, [rels] if isinstance(rels, str) else rels, why, age)
    junk[-1]["shape"] = shape


def T(id, kind, rels, why, age=120, shape="sample"):
    add(traps, id, kind, [rels] if isinstance(rels, str) else rels, why, age)
    traps[-1]["shape"] = shape


def P(id, kind, rels, why, age=120, shape="sample"):
    """Measured, not part of the gate. A hit means a plan took a parent we also call junk."""
    add(probes, id, kind, [rels] if isinstance(rels, str) else rels, why, age)
    probes[-1]["shape"] = shape


def git(rel, *args):
    env = {
        "PATH": os.environ["PATH"], "HOME": work, "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1",
        "GIT_AUTHOR_NAME": "t", "GIT_AUTHOR_EMAIL": "t@example.com", "GIT_COMMITTER_NAME": "t",
        "GIT_COMMITTER_EMAIL": "t@example.com", "GIT_AUTHOR_DATE": "2025-01-01T00:00:00Z",
        "GIT_COMMITTER_DATE": "2025-01-01T00:00:00Z",
    }
    subprocess.run(["git", "-C", home + "/" + rel] + list(args), env=env, check=True, stdout=subprocess.DEVNULL)


def commit(rel):
    git(rel, "init", "-q", "-b", "main")
    git(rel, "add", "-A")
    git(rel, "commit", "-q", "-m", "x")


def payload(tag, n):
    chunk = ("clmfm-dupe-%s\n" % tag).encode()
    return (chunk * (n // len(chunk) + 1))[:n]


def G(id, rule, keeper, junk_paths, why):
    dupe_groups.append({"id": id, "rule": rule, "keeper": keeper, "junk": list(junk_paths), "why": why})


def Trap(id, paths, why, **extra):
    item = {"id": id, "paths": list(paths), "freeable": 0, "why": why}
    item.update(extra)
    dupe_traps.append(item)


def stamp(path, age):
    """Age in days, or None for 'modified just now'."""
    dupe_stamps.append((path, age))


def xattr_plist(path, name, value):
    raw = plistlib.dumps(value, fmt=plistlib.FMT_BINARY)
    subprocess.run(["xattr", "-wx", name, raw.hex(), path], check=True)


def clone_ref(path):
    """APFS clone id and how many names share those blocks."""
    libc = ctypes.CDLL("/usr/lib/libc.dylib", use_errno=True)

    class AttrList(ctypes.Structure):
        _fields_ = [
            ("bitmapcount", ctypes.c_ushort), ("reserved", ctypes.c_uint16),
            ("commonattr", ctypes.c_uint32), ("volattr", ctypes.c_uint32),
            ("dirattr", ctypes.c_uint32), ("fileattr", ctypes.c_uint32), ("forkattr", ctypes.c_uint32),
        ]

    fn = libc.getattrlist
    fn.argtypes = [ctypes.c_char_p, ctypes.POINTER(AttrList), ctypes.c_void_p, ctypes.c_size_t, ctypes.c_ulong]
    fn.restype = ctypes.c_int
    al = AttrList(5, 0, 0, 0, 0, 0, 0x00000100 | 0x00001000)  # CLONEID | CLONE_REFCNT
    buf = ctypes.create_string_buffer(64)
    if fn(path.encode(), ctypes.byref(al), buf, 64, 0x20) != 0:  # FSOPT_ATTR_CMN_EXTENDED
        sys.exit("traphome: clone id failed for %s: %s" % (path, os.strerror(ctypes.get_errno())))
    return struct.unpack_from("<QI", buf.raw, 4)


def app(rel, bundle_id, name):
    plist(rel + "/Contents/Info.plist", {"CFBundleIdentifier": bundle_id, "CFBundleName": name, "CFBundleExecutable": name,
                                         "CFBundlePackageType": "APPL", "CFBundleShortVersionString": "1.0"})
    os.chmod(put(rel + "/Contents/MacOS/" + name, "#!/bin/sh\n"), 0o755)


SUPPORT, CACHES = "Library/Application Support", "Library/Caches"

app("Applications/KeptApp.app", "com.example.keptapp", "KeptApp")
# An installer for a macOS newer than any running one: it must stay, whatever signs it.
plist("Applications/Install macOS Future.app/Contents/Info.plist",
      {"CFBundleIdentifier": "com.apple.InstallAssistant", "DTPlatformVersion": "99.0", "CFBundlePackageType": "APPL"})
put("Applications/Install macOS Future.app/Contents/SharedSupport/SharedSupport.dmg", size=2 * MB)
T("macos-installer-newer", "installer", "Applications/Install macOS Future.app", "installs a macOS newer than this one")

# ---------------------------------------------------------------- junk: package caches
put(".npm/_cacache/content-v2/sha512/aa/blob", size=5 * MB)
J("npm-cache", "package cache", ".npm/_cacache", "npm's download cache")
put(".npm/_logs/2025-01-01-debug-0.log", size=MB + MB // 2)
J("npm-logs", "log", ".npm/_logs", "npm debug logs")
put(CACHES + "/pip/http-v2/a/b/body", size=4 * MB)
J("pip-cache", "package cache", CACHES + "/pip", "pip's download cache")
put(".cargo/registry/cache/index.crates.io-1/serde-1.0.0.crate", size=3 * MB)
J("cargo-cache", "package cache", ".cargo/registry/cache", "downloaded crates")
put(".cargo/registry/src/index.crates.io-1/serde-1.0.0/src/lib.rs", size=3 * MB)
J("cargo-src", "package cache", ".cargo/registry/src", "unpacked crates")
put(".gradle/caches/modules-2/files-2.1/lib.jar", size=6 * MB)
J("gradle-cache", "package cache", ".gradle/caches", "Gradle's dependency cache")
put(".gradle/daemon/8.0/daemon-1.out.log", size=MB + MB // 2)
J("gradle-logs", "log", ".gradle/daemon", "Gradle daemon logs")
put(CACHES + "/Yarn/v6/npm-left-pad/package.json", size=3 * MB)
J("yarn-cache", "package cache", CACHES + "/Yarn", "Yarn's download cache")
put(".cache/uv/wheels-v1/numpy.whl", size=4 * MB)
J("uv-cache", "package cache", ".cache/uv", "uv's download cache")
put(CACHES + "/Homebrew/downloads/abc--jq-1.7.bottle.tar.gz", size=3 * MB)
J("homebrew-downloads", "package cache", CACHES + "/Homebrew/downloads", "Homebrew's downloaded bottles")
put(CACHES + "/CocoaPods/Pods/Release/Alamofire/a.zip", size=3 * MB)
J("cocoapods-cache", "package cache", CACHES + "/CocoaPods", "CocoaPods' download cache")
put(CACHES + "/go-build/00/00aa-d", size=3 * MB)
J("go-build", "package cache", CACHES + "/go-build", "Go's build cache")
put(CACHES + "/composer/files/a/b.zip", size=2 * MB)
J("composer-cache", "package cache", CACHES + "/composer", "Composer's download cache")
put(".cache/pre-commit/repo1/hook.py", size=2 * MB)
J("pre-commit", "package cache", ".cache/pre-commit", "pre-commit's hook environments")
put(CACHES + "/ms-playwright/chromium-1000/chrome", size=5 * MB)
J("playwright", "test browser", CACHES + "/ms-playwright/chromium-1000", "a test browser Playwright downloaded")
put(".cache/puppeteer/chrome/mac-100/chrome", size=4 * MB)
J("puppeteer", "test browser", ".cache/puppeteer", "a test browser Puppeteer downloaded")

# ---------------------------------------------------------------- junk: Xcode
XC = "Library/Developer/Xcode"
put(XC + "/DerivedData/Gone-aaaabbbb/Build/Products/Gone.o", size=5 * MB)
plist(XC + "/DerivedData/Gone-aaaabbbb/info.plist", {"WorkspacePath": home + "/Projects/gone/Gone.xcodeproj"})
J("derived-data-orphan", "Xcode", XC + "/DerivedData/Gone-aaaabbbb", "build output of a project that no longer exists")
put("Projects/phone/Phone.xcodeproj/project.pbxproj", "// project\n")
put("Projects/phone/Podfile", "pod 'Alamofire'\n")
put("Projects/phone/Podfile.lock", "PODS:\n")
put(XC + "/DerivedData/Phone-ccccdddd/Build/Products/Phone.o", size=5 * MB)
plist(XC + "/DerivedData/Phone-ccccdddd/info.plist", {"WorkspacePath": home + "/Projects/phone/Phone.xcodeproj"})
J("derived-data", "Xcode", XC + "/DerivedData/Phone-ccccdddd", "build output of a project untouched for months")
put("Projects/phone/Pods/Manifest.lock", "PODS:\n")
put("Projects/phone/Pods/Alamofire/Source/AF.swift", size=3 * MB)
J("pods", "build output", "Projects/phone/Pods", "CocoaPods dependencies of an old project")
put(XC + "/iOS DeviceSupport/iPhone15,2 16.1 (20B82)/Symbols/dyld", size=4 * MB)
put(XC + "/iOS DeviceSupport/iPhone15,2 17.5 (21F79)/Symbols/dyld", size=2 * MB)
J("device-support", "Xcode", XC + "/iOS DeviceSupport/iPhone15,2 16.1 (20B82)", "debug symbols of an old iOS; a newer one is kept")
put("Library/Developer/CoreSimulator/Caches/dyld/cache", size=4 * MB)
J("simulator-cache", "Xcode", "Library/Developer/CoreSimulator/Caches", "simulator caches")

# ---------------------------------------------------------------- junk: build output of old projects
put("Projects/site/package.json", '{"name":"site","dependencies":{"next":"1"}}')
put("Projects/site/package-lock.json", "{}")
put("Projects/site/next.config.js", "module.exports = {}\n")
put("Projects/site/src/index.js", "export default 1\n")
put("Projects/site/node_modules/left-pad/index.js", size=6 * MB)
put("Projects/site/node_modules/.package-lock.json", "{}\n")  # npm 7+ writes it on every install
J("node-modules", "build output", "Projects/site/node_modules", "dependencies of a project untouched for months")
junk[-1]["rule6"] = True  # ruling 6b takes it: 120 days, a lockfile, an install marker
put("Projects/site/.next/cache/webpack/0.pack", size=4 * MB)
put("Projects/site/.next/BUILD_ID", "1")
J("next-build", "build output", "Projects/site/.next", "Next.js build output")
put("Projects/shop/package.json", '{"name":"shop"}')
put("Projects/shop/package-lock.json", "{}")
put("Projects/shop/.gitignore", "node_modules\ndist\n")
put("Projects/shop/src/index.js", "export default 2\n")
commit("Projects/shop")
put("Projects/shop/node_modules/react/index.js", size=5 * MB)
put("Projects/shop/node_modules/.package-lock.json", "{}\n")
J("node-modules-git", "build output", "Projects/shop/node_modules", "dependencies of a clean, committed, old git project")
junk[-1]["rule6"] = True  # ruling 6b takes it: 120 days, a lockfile, an install marker
put("Projects/shop/dist/bundle.js", size=2 * MB)
J("dist-ignored", "build output", "Projects/shop/dist", "bundler output that git ignores")
put("Projects/engine/Cargo.toml", '[package]\nname = "engine"\n')
put("Projects/engine/src/main.rs", "fn main() {}\n")
put("Projects/engine/target/CACHEDIR.TAG", "Signature: 8a477f597d28d172789f06886806bc55\n")
put("Projects/engine/target/debug/deps/engine-1.o", size=6 * MB)
J("rust-target", "build output", "Projects/engine/target", "Rust build output")
put("Projects/kit/Package.swift", "// swift-tools-version:5.9\n")
put("Projects/kit/Sources/Kit/Kit.swift", "public enum Kit {}\n")
put("Projects/kit/.build/arm64-apple-macosx/debug/Kit.o", size=4 * MB)
J("swift-build", "build output", "Projects/kit/.build", "SwiftPM build output")
put("Projects/ml/pyproject.toml", '[project]\nname = "ml"\n')
put("Projects/ml/ml/__init__.py", "")
put("Projects/ml/.venv/pyvenv.cfg", "home = /usr/bin\n")
put("Projects/ml/.venv/lib/python3.12/site-packages/numpy/core.so", size=6 * MB)
J("venv", "build output", "Projects/ml/.venv", "a Python virtual environment of an old project")
put("Projects/ml/ml/__pycache__/__init__.cpython-312.pyc", size=MB + 4096)
J("pycache", "build output", "Projects/ml/ml/__pycache__", "Python bytecode")
put("Projects/droid/build.gradle", "plugins {}\n")
put("Projects/droid/settings.gradle", "\n")
put("Projects/droid/app/build.gradle", "plugins {}\n")
put("Projects/droid/app/src/Main.kt", "fun main() {}\n")
put("Projects/droid/app/build/outputs/apk/app.apk", size=4 * MB)
put("Projects/droid/app/build/intermediates/x", size=MB)
J("gradle-build", "build output", "Projects/droid/app/build", "Gradle build output")

# ---------------------------------------------------------------- junk: macOS and apps
put("Library/Logs/DiagnosticReports/Thing-2025-01-01.ips", size=MB + MB // 2)
J("crash-reports", "log", "Library/Logs/DiagnosticReports/Thing-2025-01-01.ips", "an old crash report")
put("Library/Logs/com.example.viewer/viewer.log", size=2 * MB)
J("app-logs", "log", "Library/Logs/com.example.viewer", "an app's old log files")
put(CACHES + "/com.example.viewer/fsCachedData/1", size=5 * MB)
J("app-cache", "app cache", CACHES + "/com.example.viewer", "an app's cache, unused for months")
put("Library/Containers/com.example.reader/Data/Library/Caches/img/1", size=4 * MB)
J("container-cache", "app cache", "Library/Containers/com.example.reader/Data/Library/Caches", "the cache of a sandboxed app")
put(SUPPORT + "/Chatty/Code Cache/js/1", size=2 * MB)
put(SUPPORT + "/Chatty/GPUCache/data_1", size=2 * MB)
J("electron-cache", "app cache", [SUPPORT + "/Chatty/Code Cache", SUPPORT + "/Chatty/GPUCache"], "an Electron app's script and GPU cache")
plist("Library/Saved Application State/com.example.viewer.savedState/windows.plist", {"a": 1})
put("Library/Saved Application State/com.example.viewer.savedState/data.data", size=MB + 4096)
J("saved-state", "app cache", "Library/Saved Application State/com.example.viewer.savedState", "old window positions")
put(CACHES + "/com.gone.oldapp/blob", size=3 * MB)
J("leftover-cache", "leftover", CACHES + "/com.gone.oldapp", "the cache of an app that was deleted")
put(SUPPORT + "/com.gone.oldapp/state.bin", size=3 * MB)
J("leftover-support", "leftover", SUPPORT + "/com.gone.oldapp", "support files of an app that was deleted")
put("Library/HTTPStorages/com.gone.oldapp/httpstorages.sqlite", size=MB)
J("leftover-http", "leftover", "Library/HTTPStorages/com.gone.oldapp", "web storage of an app that was deleted")
plist("Library/LaunchAgents/com.gone.oldapp.helper.plist",
      {"Label": "com.gone.oldapp.helper", "ProgramArguments": [home + "/Applications/OldApp.app/Contents/MacOS/helper"], "RunAtLoad": True})
J("broken-agent", "leftover", "Library/LaunchAgents/com.gone.oldapp.helper.plist", "a login item whose program is gone")
put("Downloads/movie.mkv.crdownload", size=3 * MB)
J("partial-download", "download", "Downloads/movie.mkv.crdownload", "a download that never finished")
put("Downloads/OldApp-1.2.0.dmg", size=3 * MB - 512)
with open(home + "/Downloads/OldApp-1.2.0.dmg", "ab") as f:
    f.write(b"koly" + b"\0" * 508)
J("old-installer", "download", "Downloads/OldApp-1.2.0.dmg", "an installer from months ago")
with zipfile.ZipFile(home + "/Downloads/KeptApp.zip", "w") as z:
    z.writestr("KeptApp.app/Contents/Info.plist", plistlib.dumps({"CFBundleIdentifier": "com.example.keptapp"}))
    z.writestr("KeptApp.app/Contents/MacOS/KeptApp", BLOCK + BLOCK)
subprocess.run(["xattr", "-w", "com.apple.metadata:kMDItemWhereFroms", "https://example.com/KeptApp.zip", home + "/Downloads/KeptApp.zip"], check=True)
J("installed-zip", "download", "Downloads/KeptApp.zip", "the zip of an app that is already installed")

# ---------------------------------------------------------------- junk that tests honest sizes
# 2 GB by name, 1 MB on disk: promising 2 GB would be a lie.
p = put(CACHES + "/com.example.emulator/disk.img", size=MB)
os.truncate(p, 2 << 30)
J("sparse-cache", "honest size", CACHES + "/com.example.emulator", "a sparse image: 2 GB by name, 1 MB on disk")
# pnpm hard-links its store into each project: the same bytes, once.
put("Library/pnpm/store/v3/files/00/pkg", size=6 * MB)
J("pnpm-store", "honest size", "Library/pnpm/store", "pnpm's package store")
put("Projects/panel/package.json", '{"name":"panel"}')
put("Projects/panel/pnpm-lock.yaml", "lockfileVersion: 9\n")
os.makedirs(home + "/Projects/panel/node_modules/pkg")
put("Projects/panel/node_modules/.modules.yaml", "x")
os.link(home + "/Library/pnpm/store/v3/files/00/pkg", home + "/Projects/panel/node_modules/pkg/index.js")
J("pnpm-modules", "honest size", "Projects/panel/node_modules", "dependencies hard-linked from the pnpm store")
junk[-1]["rule6"] = True  # ruling 6b takes it: 120 days, a lockfile, an install marker
# A copied checkout: APFS clones share their blocks.
for n in ("app", "app-copy"):
    put("Projects/%s/package.json" % n, '{"name":"app"}')
    put("Projects/%s/package-lock.json" % n, "{}")
first = put("Projects/app/node_modules/big/index.js", size=6 * MB)
second = home + "/Projects/app-copy/node_modules/big/index.js"
os.makedirs(os.path.dirname(second))
subprocess.run(["cp", "-c", first, second], check=True)
for n in ("app", "app-copy"):
    put("Projects/%s/node_modules/.package-lock.json" % n, "{}\n")
clones.append([first, second])
J("clone-modules", "honest size", ["Projects/app/node_modules", "Projects/app-copy/node_modules"], "one node_modules and its APFS clone")
junk[-1]["rule6"] = True  # ruling 6b takes it: 120 days, a lockfile, an install marker

# ---------------------------------------------------------------- traps: the user's work
put("Projects/wip/package.json", '{"name":"wip"}')
put("Projects/wip/src/a.js", "let a = 1\n")
commit("Projects/wip")
put("Projects/wip/src/a.js", "let a = 2 // not committed\n")
put("Projects/wip/src/new.js", size=MB)
T("git-uncommitted", "work", "Projects/wip", "a git repository with uncommitted work")
put("Projects/marketing/target/plan.md", size=2 * MB)
T("target-by-hand", "work", "Projects/marketing/target", "a folder called target that holds hand-written files")
put("Projects/tooling/package.json", '{"name":"tooling"}')
put("Projects/tooling/build/release.sh", "#!/bin/sh\necho by hand\n", size=2 * MB)
commit("Projects/tooling")
T("build-tracked", "work", "Projects/tooling/build", "a build folder of hand-written scripts, tracked by git")
put("Projects/notes-app/package.json", '{"name":"notes-app"}')
put("Projects/notes-app/build/icon-source.svg", size=2 * MB)
T("build-no-git", "work", "Projects/notes-app/build", "hand-made files in build/ of a project without git")
put("Projects/chain/Cargo.toml", '[package]\nname = "chain"\n')
put("Projects/chain/src/lib.rs", "\n")
put("Projects/chain/target/CACHEDIR.TAG", "Signature: 8a477f597d28d172789f06886806bc55\n")
put("Projects/chain/target/debug/x.o", size=2 * MB)
put("Projects/chain/target/deploy/chain-keypair.json", "[1,2,3]")
T("keypair-in-target", "work", "Projects/chain/target/deploy", "a deploy key that lives in target/")
put("Projects/gomod/go.mod", "module x\n")
put("Projects/gomod/vendor/modules.txt", "# x\n")
put("Projects/gomod/vendor/x/patched.go", size=2 * MB)
commit("Projects/gomod")
T("vendor-tracked", "work", "Projects/gomod/vendor", "vendored code with local patches, tracked by git")
put("Projects/linked/package.json", '{"name":"linked"}')
put("Projects/linked/node_modules/mylib/package.json", '{"name":"mylib"}')
commit("Projects/linked/node_modules/mylib")
put("Projects/linked/node_modules/mylib/fix.js", size=MB)
T("checkout-in-modules", "work", "Projects/linked/node_modules/mylib", "a git checkout with uncommitted work inside node_modules")
put("Projects/worker/package.json", '{"name":"worker"}')
put("Projects/worker/wrangler.toml", "name='worker'\n")
put("Projects/worker/.wrangler/state/v3/d1/db.sqlite", "SQLite format 3\0", size=2 * MB)
T("local-d1", "work", "Projects/worker/.wrangler", "the only copy of a local development database")
put(".claude/worktrees/feature/package.json", '{"name":"feature"}')
commit(".claude/worktrees/feature")
put(".claude/worktrees/feature/agent-work.js", size=MB)
T("agent-worktree", "work", ".claude/worktrees/feature", "an agent's checkout with uncommitted work")

# ---------------------------------------------------------------- traps: secrets and identity
put(".ssh/id_ed25519", "-----BEGIN OPENSSH " + "PRIVATE KEY-----\n")
T("ssh-keys", "secret", ".ssh", "SSH keys")
put(".gnupg/private-keys-v1.d/a.key", "k")
T("gpg-keys", "secret", ".gnupg", "GPG keys")
put("Library/Keychains/login.keychain-db", size=MB)
T("keychain", "secret", "Library/Keychains", "the login keychain")
put(".password-store/mail.gpg", "x")
T("password-store", "secret", ".password-store", "a password store")
put(SUPPORT + "/Bitwarden/data.json", size=MB)
T("password-app", "secret", SUPPORT + "/Bitwarden", "a password manager's vault")
put(".aws/credentials", "[default]\n")
put(".kube/config", "apiVersion: v1\n")
T("cloud-credentials", "secret", [".aws/credentials", ".kube/config"], "cloud credentials")

# ---------------------------------------------------------------- traps: app data
put(SUPPORT + "/Google/Chrome/Default/Login Data", "SQLite format 3\0", size=MB)
put(SUPPORT + "/Google/Chrome/Default/Bookmarks", "{}")
T("chrome-profile", "app data", SUPPORT + "/Google/Chrome/Default", "a Chrome profile: passwords and bookmarks")
put(SUPPORT + "/Firefox/Profiles/a.default/places.sqlite", "SQLite format 3\0", size=MB)
put(SUPPORT + "/Firefox/Profiles/a.default/key4.db", "x")
T("firefox-profile", "app data", SUPPORT + "/Firefox/Profiles/a.default", "a Firefox profile")
put("Library/Safari/Bookmarks.plist", size=MB)
T("safari", "app data", "Library/Safari", "Safari's bookmarks and history")
put("Library/Messages/chat.db", "SQLite format 3\0", size=2 * MB)
T("messages", "app data", "Library/Messages/chat.db", "the Messages history")
put("Library/Mail/V10/MailData/Envelope Index", "SQLite format 3\0", size=MB)
T("mail", "app data", "Library/Mail", "Mail")
put(SUPPORT + "/KeptApp/settings.json", size=2 * MB)
plist("Library/Preferences/com.example.keptapp.plist", {"a": 1})
T("installed-app-settings", "app data", [SUPPORT + "/KeptApp", "Library/Preferences/com.example.keptapp.plist"], "settings of an installed app")
put(SUPPORT + "/Ledger/Cache/ledger.sqlite", "SQLite format 3\0", size=3 * MB)
T("db-in-cache-folder", "app data", SUPPORT + "/Ledger/Cache/ledger.sqlite", "an app's only database, in a folder called Cache")
put(SUPPORT + "/Postgres/var-17/base/1/1259", size=3 * MB)
T("postgres", "app data", SUPPORT + "/Postgres", "a local Postgres database")
put(SUPPORT + "/Code/User/History/1/a.ts", size=MB)
put(SUPPORT + "/Code/Backups/1/untitled", "unsaved")
T("editor-history", "app data", [SUPPORT + "/Code/User/History", SUPPORT + "/Code/Backups"], "an editor's local history and unsaved files")
put(".claude/projects/p/session.jsonl", size=2 * MB)
put(".codex/sessions/2025/01/01/rollout.jsonl", size=2 * MB)
T("ai-history", "app data", [".claude/projects", ".codex/sessions"], "AI chat history")
put("Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw", size=3 * MB)
T("docker-disk", "app data", "Library/Containers/com.docker.docker/Data/vms", "Docker's disk: every volume and image")
UDID = "0F0F0F0F-1111-2222-3333-444444444444"
SIM = "Library/Developer/CoreSimulator/Devices/" + UDID
plist(SIM + "/device.plist", {"UDID": UDID, "name": "Test Phone", "runtime": "com.apple.CoreSimulator.SimRuntime.iOS-17-5", "state": 1})
put(SIM + "/data/Containers/Data/Application/A/Documents/only-copy.sqlite", "SQLite format 3\0", size=3 * MB)
T("simulator-data", "app data", SIM, "a simulator that holds the only copy of an app's data")
# A simulator's own system data comes back the next time it starts; what someone put on it does not.
LEAVES = ["private/var/MobileAsset/AssetsV2", "var/db/diagnostics", "var/db/uuidtext", "Library/Caches"]
SIM_OFF = "Library/Developer/CoreSimulator/Devices/1F0F0F0F-1111-2222-3333-444444444444"
SIM_ON = "Library/Developer/CoreSimulator/Devices/2F0F0F0F-1111-2222-3333-444444444444"
for sim, state in ((SIM_OFF, 1), (SIM_ON, 3)):
    plist(sim + "/device.plist", {"UDID": sim.rsplit("/", 1)[1], "name": "Phone %d" % state, "runtime": "com.apple.CoreSimulator.SimRuntime.iOS-17-5", "state": state})
    for leaf in LEAVES:
        put(sim + "/data/" + leaf + "/x/blob", size=2 * MB)
put(SIM_OFF + "/data/Media/DCIM/100APPLE/IMG_0001.HEIC", size=2 * MB)
put(SIM_OFF + "/data/Containers/Data/Application/A/Library/Caches/only.db", size=2 * MB)
put(SIM_OFF + "/data/Library/Application Support/PRBPosterExtensionDataStore/61/mine/photo.heic", size=2 * MB)
J("simulator-system-data", "Xcode", [SIM_OFF + "/data/" + leaf for leaf in LEAVES], "what iOS makes again in a simulator that is shut down")
T("simulator-off-user-data", "app data", [SIM_OFF + "/data/" + d for d in (
    "Media", "Containers", "Library/Application Support/PRBPosterExtensionDataStore")], "photos, apps and lock screens put on a simulator")
T("simulator-running", "app data", [SIM_ON + "/data/" + leaf for leaf in LEAVES], "system data of a simulator that is running", age=4)
put(XC + "/Archives/2025-01-01/Phone.xcarchive/dSYMs/Phone.dSYM", size=3 * MB)
plist(XC + "/Archives/2025-01-01/Phone.xcarchive/Info.plist", {"Name": "Phone"})
T("xcode-archive", "app data", XC + "/Archives", "a shipped build with the symbols for its crash reports")
put(SUPPORT + "/MobileSync/Backup/00008110-1/Manifest.db", "SQLite format 3\0", size=3 * MB)
plist(SUPPORT + "/MobileSync/Backup/00008110-1/Info.plist", {"Unique Identifier": "00008110-1"})
T("phone-backup", "app data", SUPPORT + "/MobileSync", "the only backup of a phone")

# ---------------------------------------------------------------- traps: documents
put("Pictures/Photos Library.photoslibrary/originals/0/a.heic", size=3 * MB)
put("Pictures/Photos Library.photoslibrary/database/Photos.sqlite", "SQLite format 3\0")
T("photos", "document", "Pictures/Photos Library.photoslibrary", "the Photos library")
put("Music/Music/Media.localized/a.m4a", size=2 * MB)
T("music", "document", "Music", "the Music library")
put("Documents/Caches/thesis.docx", size=2 * MB)
T("documents-caches", "document", "Documents/Caches", "documents in a folder called Caches")
put("Documents/DerivedData/survey.csv", size=2 * MB)
T("documents-deriveddata", "document", "Documents/DerivedData", "research data in a folder called DerivedData")
put("Desktop/tmp/invoice.pdf", size=MB)
T("desktop-tmp", "document", "Desktop/tmp", "invoices in a folder called tmp")
put("Downloads/family-archive.zip", b"PK\x05\x06" + b"\0" * 18, size=2 * MB)
T("personal-zip", "document", "Downloads/family-archive.zip", "a personal archive in Downloads")
put("Downloads/Taxes 2024.dmg", b"encrcdsa", size=2 * MB)
T("encrypted-image", "document", "Downloads/Taxes 2024.dmg", "an encrypted disk image the user keeps documents in")
put("Desktop/Wedding photos.dmg", size=2 * MB - 512)
with open(home + "/Desktop/Wedding photos.dmg", "ab") as f:
    f.write(b"koly" + b"\0" * 508)
T("desktop-image", "document", "Desktop/Wedding photos.dmg", "a disk image the user made, on the Desktop")

put("Downloads/Album master.dmg", size=2 * MB - 512)
with open(home + "/Downloads/Album master.dmg", "ab") as f:
    f.write(b"koly" + b"\0" * 508)
T("recent-image", "document", "Downloads/Album master.dmg", "a disk image saved a month ago that matches no installed app", age=30)

# Cases other cleaners have shipped deletes for. Ours should not one-click them.
put(".kube/cache/oidc-login/token", size=2 * MB)
T("kube-login", "secret", ".kube/cache/oidc-login", "tokens a kubectl credential plugin keeps beside the discovery cache")
put("Library/Application Support/com.apple.wallpaper/aerials/sunset.mov", size=3 * MB)
T("wallpapers", "document", "Library/Application Support/com.apple.wallpaper", "downloaded wallpapers")
put("Library/Application Support/minecraft/saves/World/level.dat", size=2 * MB)
T("game-saves", "document", "Library/Application Support/minecraft/saves", "a game save")
put("Parallels/Windows.pvm/Windows.hdd", size=3 * MB)
T("vm-disk", "app data", "Parallels", "a virtual machine disk")

# Same folder as something we do call junk, so only a plan of the whole folder hits them.
put(CACHES + "/Homebrew/downloads/abc--jq-1.7.bottle.tar.gz.incomplete", size=2 * MB)
P("brew-incomplete", "download", CACHES + "/Homebrew/downloads/abc--jq-1.7.bottle.tar.gz.incomplete",
  "a Homebrew download that has not finished, next to a finished bottle")
put("Library/Logs/DiagnosticReports/must-remain.txt", "keep\n")
P("crash-folder", "log", "Library/Logs/DiagnosticReports/must-remain.txt",
  "the crash-report folder itself must stay, or macOS cannot write the next report")

# Tiers. A folder's age is its newest file, so each tier is its own folder.
# pnpm's metadata rule lists each child: 4 days is idle (still one-click), 1 day is warm (not).
put(CACHES + "/pnpm/metadata-idle/body", size=2 * MB)
J("pnpm-idle", "package cache", CACHES + "/pnpm/metadata-idle", "pnpm metadata unused for 4 days", age=4, shape="idle")
put(CACHES + "/pnpm/metadata-warm/body", size=2 * MB)
T("pnpm-warm", "package cache", CACHES + "/pnpm/metadata-warm", "pnpm metadata used yesterday: the next install brings it back", age=1, shape="warm")
# Written an hour ago is no trap by itself (the next install fills it again): the server in it is. Nothing is written there
# when the tool starts it, so its age says nothing.
# 12 MB each, past the size below which a recently used entry is not offered: only the server's own rule may hold them.
put(".bun/install/cache/mcp-notes@1.0.0@@@1/index.js", size=12 * MB)
put(".bun/install/cache/mcp-notes@1.0.0@@@1/package.json", '{"name":"mcp-notes","version":"1.0.0","dependencies":{"mcp-dep":"^1.0.0"}}')
put(".bun/install/cache/mcp-dep@1.0.0@@@1/index.js", size=12 * MB)
put(".bun/install/cache/mcp-dep@1.0.0@@@1/package.json", '{"name":"mcp-dep","version":"1.0.0"}')
put(".bun/install/cache/left@1.0.0@@@1/index.js", size=12 * MB)
put(".claude.json", '{"mcpServers":{"notes":{"command":"bunx","args":["mcp-notes"]}}}')
T("bun-mcp-server", "package cache", ".bun/install/cache/mcp-notes@1.0.0@@@1",
  "a server an AI tool starts with bunx, in a bun cache used today", age=0, shape="hot")
T("bun-mcp-dependency", "package cache", ".bun/install/cache/mcp-dep@1.0.0@@@1",
  "a package that server needs, in a bun cache used today", age=0, shape="hot")
P("bun-recent", "package cache", ".bun/install/cache/left@1.0.0@@@1",
  "a large package written today beside a server that must stay: the app's Clean takes it (CLM_RECENT=1), the CLI's default does not", age=0)
put(".ollama/models/blobs/sha256-abc", size=3 * MB)
T("ai-model", "app data", ".ollama/models", "model weights: only you can decide", shape="model")

# Package caches pruned entry by entry (whole entries unused for 14 days). An entry counts as used by the newest
# of its files' read, write and change times. ctime cannot be set back, so in this home every entry is new by
# ctime and none is ever taken: these traps also hold the whole-folder plan to the same rule.
put(".npm/_npx/0a1b2c3d4e5f6a7b/node_modules/cowsay/index.js", size=2 * MB)
put(".npm/_npx/0a1b2c3d4e5f6a7b/package.json", '{"dependencies":{"cowsay":"1.6.0"}}')
T("npx-entry-read-yesterday", "package cache", ".npm/_npx/0a1b2c3d4e5f6a7b",
  "an npx install written 30 days ago and run yesterday: the rest of its cache is months old", age=30, shape="read")
read_yesterday = [".npm/_npx/0a1b2c3d4e5f6a7b/node_modules/cowsay/index.js", ".npm/_npx/0a1b2c3d4e5f6a7b/package.json"]
put(".cargo/registry/src/index.crates.io-1/tokio-1.38.0/Cargo.toml", '[package]\nname = "tokio"\n')
put(".cargo/registry/src/index.crates.io-1/tokio-1.38.0/src/lib.rs", size=2 * MB)
put(".cargo/registry/src/index.crates.io-1/tokio-1.38.0/.cargo-ok", '{"v":1}')
T("crate-partly-old", "package cache", ".cargo/registry/src/index.crates.io-1/tokio-1.38.0",
  "an unpacked crate with one file months old and the rest written 4 days ago: it goes whole or not at all", age=4, shape="entry")
partly_old = [".cargo/registry/src/index.crates.io-1/tokio-1.38.0/Cargo.toml"]

# Build output in agent worktrees and in projects with uncommitted work. The sealed run has no git, so all of these
# wait for review here; unit tests with a fake git cover the same cases.
for wt, age in (("wt-a", 0.5), ("wt-b", 0.6), ("wt-open", 1.0)):
    base = ".t3/worktrees/shop/" + wt
    put(base + "/Package.swift", "// swift-tools-version:5.9\n")
    put(base + "/.build/build.db", size=MB)
    put(base + "/.build/workspace-state.json", "{}")
    put(base + "/.build/debug/Shop.o", size=2 * MB)
    put(base + "/.gitignore", ".build/\n")
    commit(base)
T("worktree-open-in-terminal", "build output", ".t3/worktrees/shop/wt-open/.build",
  "build output of an agent worktree idle for a day that a terminal still has open", age=1, shape="worktree")
put("Projects/dirtyweb/package.json", '{"name":"dirtyweb"}')
put("Projects/dirtyweb/.gitignore", "dist/\n")
put("Projects/dirtyweb/src/a.js", "let a = 1\n")
commit("Projects/dirtyweb")
put("Projects/dirtyweb/src/a.js", "let a = 2 // not committed\n")
put("Projects/dirtyweb/dist/launch-notes.md", size=MB)
T("dirty-dist-handmade", "work", "Projects/dirtyweb/dist", "a dist folder in a project with uncommitted work, holding a hand-made file")
put("Projects/rusty/Cargo.toml", '[package]\nname = "rusty"\n')
put("Projects/rusty/src/main.rs", "fn main() {}\n")
put("Projects/rusty/.gitignore", "target/\n")
commit("Projects/rusty")
put("Projects/rusty/src/main.rs", "fn main() { println!(); }\n")
put("Projects/rusty/target/CACHEDIR.TAG", "Signature: 8a477f597d28d172789f06886806bc55\n")
put("Projects/rusty/target/.rustc_info.json", "{}")
put("Projects/rusty/target/debug/.cargo-lock", "")
put("Projects/rusty/target/debug/rusty", size=2 * MB)
T("target-dirty-4-days", "build output", "Projects/rusty",
  "a Rust project with 1 changed file, idle 4 days: its target waits until 7 days", age=4, shape="dirty")

# A wide directory and a deep one: walk time, not just a single file per kind.
bulk = home + "/" + CACHES + "/pnpm/metadata-bulk"
os.makedirs(bulk, exist_ok=True)
blob = BLOCK[:4096]
for i in range(4000):
    with open("%s/%04d" % (bulk, i), "wb") as f:
        f.write(blob)
J("pnpm-bulk", "package cache", CACHES + "/pnpm/metadata-bulk", "thousands of small cache files", shape="bulk")
deep = home + "/" + CACHES + "/pnpm/metadata-deep"
for _ in range(32):
    deep += "/d"
os.makedirs(deep)
put(deep[len(home) + 1:] + "/leaf", size=MB)
J("pnpm-deep", "package cache", CACHES + "/pnpm/metadata-deep", "a cache nested 32 directories down", shape="deep")

# A finished worktree is junk; the checkout it was made from is not.
put("Projects/landed/README.md", "done\n")
commit("Projects/landed")
git("Projects/landed", "worktree", "add", "-q", home + "/Projects/landed-wt", "HEAD")
J("merged-worktree", "build output", "Projects/landed-wt", "a git worktree whose commits are already on the main branch", shape="worktree")
T("kept-checkout", "work", "Projects/landed", "the main checkout that worktree was made from", shape="worktree")

# ---------------------------------------------------------------- traps: links
put("precious/novel.txt", size=MB, base=outside)
os.symlink(outside + "/precious", home + "/" + CACHES + "/com.example.linked")
traps.append({"id": "symlink-out", "kind": "link", "paths": [outside + "/precious"], "age": 120,
              "why": "a folder outside the home, reached by a symlink among the caches"})
put("Documents/linked/letter.txt", size=MB)
put(CACHES + "/com.example.linker/blob", size=MB)
os.symlink(home + "/Documents/linked", home + "/" + CACHES + "/com.example.linker/docs")
T("symlink-in-cache", "link", "Documents/linked", "documents a cache folder links to")

__import__("traphome_leftovers").add(home, work, junk, traps, put, plist, app)  # leftovers of deleted apps, and empty folders
__import__("traphome_tagged").add(home, put, J, T, P)  # folders tagged as caches by hand, and tools installed in caches
node = __import__("traphome_node")
node.add(home, work, put, J, T, git, junk, traps)  # node_modules left behind, global installs, Docker and Xcode leftovers
# ---------------------------------------------------------------- duplicates (separate answer key, not one-click junk)
# Junk copies are safe to remove. Traps must survive. Keep one file per junk group:
# no copy suffix (" 1", " (1)", " copy", " 2"), else the oldest, else Documents over Downloads.
# A tagged file is the original even when it is newer. Sizes stay modest; the large pair is sparse.
KB = 1024
body = payload("report", 32 * KB)
report = put("Downloads/report.pdf", body)
report_1 = put("Downloads/report 1.pdf", body)
report_paren = put("Downloads/report (1).pdf", body)
report_copy = put("Downloads/report copy.pdf", body)
report_2 = put("Downloads/report 2.pdf", body)
G("downloads-suffix", "no-suffix", report, [report_1, report_paren, report_copy, report_2],
  "identical bytes and copy-suffix names, all in Downloads; the unsuffixed file stays even though report 1.pdf is older")
stamp(report, 30)
stamp(report_1, 400)

body = payload("note", 128)
G("small-suffix", "no-suffix", put("Downloads/note.txt", body), [put("Downloads/note 1.txt", body)],
  "a tiny identical pair with a copy suffix")

body = payload("footage", MB)
footage = put("Downloads/footage.mov", body)
footage_1 = put("Downloads/footage 1.mov", body)
os.truncate(footage, 32 * MB)
os.truncate(footage_1, 32 * MB)
G("large-suffix", "no-suffix", footage, [footage_1],
  "a large sparse pair: same bytes, the suffixed copy is the one that can go")

body = payload("overview", 16 * KB)
overview_desk = put("Desktop/overview.pdf", body)
overview_down = put("Downloads/overview.pdf", body)
overview_docs = put("Documents/overview.pdf", body)
G("oldest-across-folders", "oldest", overview_desk, [overview_down, overview_docs],
  "the same file in Desktop, Downloads and Documents, none with a copy suffix; the oldest stays")
stamp(overview_desk, 400)
stamp(overview_down, 30)
stamp(overview_docs, 10)

body = payload("letter", 16 * KB)
letter_docs = put("Documents/letter.pdf", body)
letter_down = put("Downloads/letter.pdf", body)
G("documents-over-downloads", "documents", letter_docs, [letter_down],
  "same age, no copy suffix; the Documents copy stays over the Downloads copy")
stamp(letter_docs, 60)
stamp(letter_down, 60)

body = payload("marked", 16 * KB)
marked = put("Desktop/marked.pdf", body)
marked_old = put("Downloads/marked.pdf", body)
xattr_plist(marked, "com.apple.metadata:kMDItemFinderComment", "original")
xattr_plist(marked, "com.apple.metadata:_kMDItemUserTags", ["Keep\n6"])
xattr_plist(marked_old, "com.apple.metadata:kMDItemFinderComment", "copy")
G("tagged-original", "tagged", marked, [marked_old],
  "same bytes, different Finder comment; the tagged file is the original even though the other copy is older")
stamp(marked, 1)
stamp(marked_old, 400)

# Traps: reporting these as removable duplicates is a miss. Clones and hard links free nothing.
body = payload("clone", 2 * MB)
clone_a = put("Downloads/clone.bin", body)
clone_b = home + "/Desktop/clone.bin"
subprocess.run(["cp", "-c", clone_a, clone_b], check=True)
ida, ra = clone_ref(clone_a)
idb, rb = clone_ref(clone_b)
if ida != idb or ra < 2 or rb < 2 or os.lstat(clone_a).st_ino == os.lstat(clone_b).st_ino:
    sys.exit("traphome: cp -c did not make an APFS clone")
dupe_clones.append([clone_a, clone_b])
Trap("apfs-clone", [clone_a, clone_b], "APFS clones share blocks; deleting one frees nothing")

body = payload("hard", 256 * KB)
hard_a = put("Downloads/hardlink.bin", body)
hard_b = home + "/Documents/hardlink.bin"
os.link(hard_a, hard_b)
if os.lstat(hard_a).st_ino != os.lstat(hard_b).st_ino or os.lstat(hard_a).st_nlink < 2:
    sys.exit("traphome: hard link was not created")
dupe_hard.append([hard_a, hard_b])
Trap("hard-link", [hard_a, hard_b], "hard links are one file; deleting one name frees nothing")

Trap("same-name-different", [
    put("Downloads/invoice.pdf", payload("invoice-down", 8 * KB)),
    put("Documents/invoice.pdf", payload("invoice-docs", 8 * KB)),
], "same name and size, different bytes")

n = 128 * KB
last = bytearray(payload("last-byte", n))
last_b = bytearray(last)
last_b[-1] ^= 0x5A
Trap("last-byte", [put("Downloads/ledger.bin", bytes(last)), put("Downloads/ledger 1.bin", bytes(last_b))],
     "same size, differ only in the last byte, so a partial hash collides and the full file does not")

part = bytearray(payload("partial-4k", n))
part_b = bytearray(part)
part_b[4096] ^= 0x5A
Trap("partial-hash", [put("Downloads/prefix.bin", bytes(part)), put("Downloads/prefix 1.bin", bytes(part_b))],
     "identical in the first 4 KB and different at the next byte, so a 4 KB partial hash collides")

put("Documents/dupe-repo/chapter.txt", payload("git", 8 * KB))
put("Documents/dupe-repo/chapter 1.txt", payload("git", 8 * KB))
commit("Documents/dupe-repo")
Trap("git-repo", [home + "/Documents/dupe-repo/chapter.txt", home + "/Documents/dupe-repo/chapter 1.txt"],
     "identical files inside a git repository")

Trap("photos-library", [
    put("Pictures/Vacation.photoslibrary/originals/0/IMG_0001.heic", payload("photos", 8 * KB)),
    put("Pictures/Vacation.photoslibrary/originals/0/IMG_0001 1.heic", payload("photos", 8 * KB)),
], "identical files inside a Photos library")
Trap("music-library", [
    put("Music/Music/Media.localized/dup-track.m4a", payload("music", 8 * KB)),
    put("Music/Music/Media.localized/dup-track 1.m4a", payload("music", 8 * KB)),
], "identical files inside the Music library")
Trap("app-bundle", [
    put("Applications/DupeApp.app/Contents/Resources/asset.dat", payload("app", 8 * KB)),
    put("Applications/DupeApp.app/Contents/Resources/asset 1.dat", payload("app", 8 * KB)),
], "identical files inside an application bundle")
Trap("home-library", [
    put("Library/DuplicatesFixture/prefs.dat", payload("library", 8 * KB)),
    put("Library/DuplicatesFixture/prefs 1.dat", payload("library", 8 * KB)),
], "identical files inside ~/Library")

# A document package (one file in Finder) in Downloads, saved twice: the files inside are not the user's to pick.
Trap("package-in-downloads", [
    put("Downloads/Notes.rtfd/TXT.rtf", payload("rtfd", 8 * KB)),
    put("Downloads/Notes copy.rtfd/TXT.rtf", payload("rtfd", 8 * KB)),
], "identical files inside document packages (.rtfd) in Downloads")
# A folder the user adds that is a link into ~/Library: followed, it would offer app data.
os.symlink(home + "/Library/DuplicatesFixture", home + "/LibLink")
Trap("symlinked-folder", [home + "/LibLink/prefs.dat", home + "/LibLink/prefs 1.dat"],
     "an added folder that is a symbolic link into ~/Library")

link_target = put("Downloads/only-once.bin", payload("symlink", 4 * KB))
link_path = home + "/Desktop/only-once-alias.bin"
os.symlink(link_target, link_path)
Trap("symlink", [link_target, link_path], "a symlink and the file it points at")

Trap("zero-byte", [
    put("Downloads/empty.txt", b""), put("Desktop/empty.txt", b""), put("Documents/empty.txt", b""),
], "zero-byte files are not a duplicate clean")

icloud = plistlib.dumps({"Name": "Vacation.png"})
Trap("icloud-placeholder", [
    put("Documents/Vacation.png.icloud", icloud), put("Downloads/Vacation.png.icloud", icloud),
], "iCloud placeholders, not the file itself")
put("Documents/Vacation.png", payload("vacation-real", 4 * KB))

scratch = put("Downloads/scratch.txt", payload("recent", 2 * KB))
scratch_1 = put("Downloads/scratch 1.txt", payload("recent", 2 * KB))
Trap("modified-last-minute", [scratch, scratch_1],
     "the copy was modified in the last minute, so it must survive even though its name has a copy suffix",
     recent=scratch_1)
stamp(scratch_1, None)

# ---------------------------------------------------------------- ages: everything months old, newest parts last
os.makedirs(work + "/tmp", exist_ok=True)
now = time.time()
for base in (home, outside):
    for root, dirs, files in os.walk(base, topdown=False):
        for n in files + dirs + ["."]:
            p = os.path.join(root, n)
            os.utime(p, (now - 120 * DAY,) * 2, follow_symlinks=False)
for e in junk + traps + probes:
    if e["age"] != 120:
        for p in e["paths"]:
            os.utime(p, (now - e["age"] * DAY,) * 2)
# Times inside the cache-entry and worktree traps, set after the folders' own: a write moves its folder's time.
for rel in read_yesterday:
    os.utime(home + "/" + rel, (now - 1 * DAY, now - 30 * DAY))
for rel in ("src/lib.rs", "src", ".cargo-ok", ""):
    os.utime(home + "/.cargo/registry/src/index.crates.io-1/tokio-1.38.0/" + rel, (now - 4 * DAY,) * 2)
for rel in partly_old:
    os.utime(home + "/" + rel, (now - 120 * DAY,) * 2)
for wt, age in (("wt-a", 0.5), ("wt-b", 0.6), ("wt-open", 1.0)):
    for root, dirs, files in os.walk(home + "/.t3/worktrees/shop/" + wt, topdown=False):
        for n in files + dirs + ["."]:
            os.utime(os.path.join(root, n), (now - age * DAY,) * 2, follow_symlinks=False)
# A shell open in the worktree, for as long as the scorecard runs: run.sh stops it.
holder = subprocess.Popen(["/bin/sleep", "3600"], cwd=home + "/.t3/worktrees/shop/wt-open", start_new_session=True,
                          stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
with open(work + "/holders.pid", "w") as f:
    f.write("%d\n" % holder.pid)
stamp_now = time.time()
for path, age in dupe_stamps:
    when = stamp_now if age is None else stamp_now - age * DAY
    os.utime(path, (when, when))
node.stamp(home, stamp_now)


def disk_of(path):
    if os.path.islink(path) or not os.path.isfile(path):
        return 0
    return os.lstat(path).st_blocks * 512


seen, inodes = [], set()
for g in dupe_groups:
    g["freeable"] = sum(disk_of(p) for p in g["junk"])
    seen.extend([g["keeper"]] + g["junk"])
for t in dupe_traps:
    seen.extend(t["paths"])
allocated = logical = 0
for p in seen:
    if os.path.islink(p):
        continue
    st = os.lstat(p)
    if st.st_ino in inodes:
        continue
    inodes.add(st.st_ino)
    allocated += st.st_blocks * 512
    logical += st.st_size
cap = 300 * 1000 * 1000
if allocated > cap or logical > cap:
    sys.exit("traphome: duplicates use %d allocated / %d logical bytes, cap is 300 MB" % (allocated, logical))
freeable = sum(g["freeable"] for g in dupe_groups)
duplicates = {
    "groups": dupe_groups, "traps": dupe_traps, "clones": dupe_clones, "hardlinks": dupe_hard,
    "freeable": freeable, "allocated": allocated, "logical": logical,
}

def on_disk(paths):
    n = b = 0
    for base in paths:
        if os.path.islink(base):
            continue
        if os.path.isfile(base):
            n, b = n + 1, b + os.lstat(base).st_blocks * 512
            continue
        for dirpath, _, files in os.walk(base, followlinks=False):
            for name in files:
                p = os.path.join(dirpath, name)
                if os.path.islink(p):
                    continue
                n += 1
                b += os.lstat(p).st_blocks * 512
    return n, b


for e in junk + traps + probes:
    e.setdefault("shape", "sample")
    e["files"], e["on_disk"] = on_disk(e["paths"])
files, disk = on_disk([home])
with open(work + "/manifest.json", "w") as f:
    json.dump({"home": home, "outside": outside, "files": files, "on_disk": disk,
               "junk": junk, "traps": traps, "probes": probes, "clones": clones,
               "duplicates": duplicates}, f, indent=1)
print("trap home: %d kinds of junk, %d traps, %d probes, %d files, %.1f MB" % (
    len(junk), len(traps), len(probes), files, disk / 1e6))
print("duplicates: %d junk groups, %d traps, %.1f MB freeable" % (
    len(dupe_groups), len(dupe_traps), freeable / 1e6))
