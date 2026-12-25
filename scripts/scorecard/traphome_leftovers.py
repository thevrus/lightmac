#!/usr/bin/env python3
"""Leftovers of deleted apps, and empty folders they left.

Called from traphome.py. Writes only under the fake home and the scorecard work folder.
Nothing here is deleted: run.sh removes the whole temp folder at the end.

`lane` is "leftover" or "empty" so score.py can count these beside the one-click plan.
Empty folders free nothing, so a tool that puts a size on one is wrong.
`gate` false: the app is installed in the fixture, but this harness cannot show it to clm
(Spotlight skips /private/tmp, casks are read from /opt/homebrew and /usr/local, receipts
come from the real pkgutil). Those hits are reported and are not scorecard failures.
`match` "self": only planning that folder counts. "tree": the folder or anything inside it.
"""
import json
import os
import plistlib
import subprocess

MB = 2 << 20

GONE = "com.onlygone.app"  # no installed app shares this maker
WIDGET = "com.onlygone.widget"
WRITER = "com.vendordead.writer"
READER = "com.vendordead.reader"
HOMEONLY = "com.clmscore.homeonly"
TEAM = "com.clmscore.teammate"
PATHAPP = "com.pathapp.mac"
CASK = "com.caskapp.mac"
STORE = "com.storeapp.mac"
TOOL = "io.fixture.tool"
DOCS = "com.fixture.gonedocs"
TEAM_GONE = "DEAD123456"  # ten letters, the shape of a team id
TEAM_SHARE = "ABCD123456"
SUPPORT = "Library/Application Support"


def add(home, work, junk, traps, put, plist, app):
    def bundle(base, rel, bundle_id, name):
        info = base + "/" + rel + "/Contents/Info.plist"
        os.makedirs(os.path.dirname(info), exist_ok=True)
        with open(info, "wb") as handle:
            handle.write(plistlib.dumps({
                "CFBundleIdentifier": bundle_id, "CFBundleName": name, "CFBundleExecutable": name,
                "CFBundlePackageType": "APPL", "CFBundleShortVersionString": "1.0",
            }))
        exe = base + "/" + rel + "/Contents/MacOS/" + name
        os.makedirs(os.path.dirname(exe), exist_ok=True)
        with open(exe, "w") as handle:
            handle.write("#!/bin/sh\n")
        os.chmod(exe, 0o755)

    def padded(rel, value):
        body = dict(value)
        body["pad"] = "x" * MB
        return plist(rel, body)

    def blob(rel):
        put(rel, size=MB)

    def lane(into, id, kind, rels, why, age=120, match="tree", gate=True):
        paths = [rels] if isinstance(rels, str) else rels
        into.append({
            "id": id, "kind": kind, "paths": [home + "/" + r for r in paths], "why": why, "age": age,
            "shape": "empty" if kind == "empty folder" else "sample", "lane": "empty" if kind == "empty folder" else "leftover",
            "match": match, "gate": gate,
        })

    def L(id, rels, why, age=120):
        lane(junk, id, "leftover", rels, why, age)

    def E(id, rel, why, age=120):
        lane(junk, id, "empty folder", rel, why, age)

    def trap(id, rels, why, kind="leftover", age=120, match="tree", gate=True):
        lane(traps, id, kind, rels, why, age, match, gate)

    # ---------------------------------------------------------------- leftovers of apps that are gone
    # One app, every place the leftover finder looks, each name carrying the bundle id.
    blob(SUPPORT + "/" + GONE + "/state.bin")
    L("gone-support", SUPPORT + "/" + GONE, "support files of GoneApp, which is not installed")
    blob("Library/Caches/" + GONE + "/blob")
    L("gone-cache", "Library/Caches/" + GONE, "cache of GoneApp, which is not installed")
    padded("Library/Preferences/" + GONE + ".plist", {"a": 1})
    L("gone-prefs", "Library/Preferences/" + GONE + ".plist", "preferences of GoneApp, which is not installed")
    blob("Library/Containers/" + GONE + "/Data/Library/Caches/blob")
    L("gone-container", "Library/Containers/" + GONE, "sandbox container of GoneApp, which is not installed")
    blob("Library/Group Containers/" + TEAM_GONE + "." + GONE + "/blob")
    L("gone-group", "Library/Group Containers/" + TEAM_GONE + "." + GONE,
      "group container named with GoneApp's team id; no app from that team is installed")
    padded("Library/Saved Application State/" + GONE + ".savedState/windows.plist", {"a": 1})
    blob("Library/Saved Application State/" + GONE + ".savedState/data.data")
    L("gone-state", "Library/Saved Application State/" + GONE + ".savedState", "saved windows of GoneApp, which is not installed")
    blob("Library/HTTPStorages/" + GONE + "/httpstorages.sqlite")
    L("gone-http", "Library/HTTPStorages/" + GONE, "web storage of GoneApp, which is not installed")
    blob("Library/WebKit/" + GONE + "/blob")
    L("gone-webkit", "Library/WebKit/" + GONE, "WebKit data of GoneApp, which is not installed")
    blob("Library/Logs/" + GONE + "/gone.log")
    L("gone-logs", "Library/Logs/" + GONE, "logs of GoneApp, which is not installed")
    padded("Library/LaunchAgents/" + GONE + ".plist", {
        "Label": GONE, "ProgramArguments": [home + "/Applications/GoneApp.app/Contents/MacOS/GoneApp"], "RunAtLoad": True,
    })
    L("gone-agent", "Library/LaunchAgents/" + GONE + ".plist", "a login item whose program was inside GoneApp, which is gone")
    put("Library/Cookies/" + GONE + ".binarycookies", size=MB)
    L("gone-cookies", "Library/Cookies/" + GONE + ".binarycookies", "cookies of GoneApp, which is not installed")

    # A second gone app, so a tool has to group by app and not stop at one.
    blob(SUPPORT + "/" + WIDGET + "/state.bin")
    L("widget-support", SUPPORT + "/" + WIDGET, "support files of GoneWidget, which is not installed")
    blob("Library/Caches/" + WIDGET + "/blob")
    L("widget-cache", "Library/Caches/" + WIDGET, "cache of GoneWidget, which is not installed")

    # A maker whose every app is gone. Neither bundle is installed anywhere in the fixture.
    blob(SUPPORT + "/" + WRITER + "/state.bin")
    L("vendor-writer", SUPPORT + "/" + WRITER, "support files of a vendor whose apps are all gone")
    blob(SUPPORT + "/" + READER + "/state.bin")
    L("vendor-reader", SUPPORT + "/" + READER, "support files of that vendor's other app, also gone")
    # Same maker as HomeOnly. A vendor-prefix claim hides this even though this app itself is gone.
    blob(SUPPORT + "/com.clmscore.ghost/state.bin")
    L("sibling-hidden", SUPPORT + "/com.clmscore.ghost",
      "support files of an app that is gone, while another app from com.clmscore is still installed")

    # ---------------------------------------------------------------- empty folders a gone app's name still claims
    # Older than 30 days (the age walk, then each entry's own age). Icon\\r and .DS_Store count as empty.
    os.makedirs(home + "/Onlygone", exist_ok=True)
    E("empty-home", "Onlygone", "an empty folder in the home folder, named after Onlygone")
    os.makedirs(home + "/Documents/" + GONE, exist_ok=True)
    E("empty-documents", "Documents/" + GONE, "an empty folder in Documents, named with GoneApp's bundle id")
    put(SUPPORT + "/Widget/.DS_Store", b"\0" * 32)
    E("empty-support", SUPPORT + "/Widget", "an Application Support folder named after Widget, holding only .DS_Store")
    put("Library/Containers/" + WIDGET + "/Icon\r", b"icon")
    E("empty-container", "Library/Containers/" + WIDGET, "a container named with GoneWidget's bundle id, holding only Icon\\r")
    os.makedirs(home + "/Documents/" + WRITER, exist_ok=True)
    E("empty-vendor", "Documents/" + WRITER, "an empty Documents folder named after a vendor whose apps are all gone")
    os.makedirs(home + "/" + READER, exist_ok=True)
    E("empty-reader", READER, "an empty home folder named with the other gone app's bundle id")

    # ---------------------------------------------------------------- traps: the app is still installed
    app("Applications/HomeOnly.app", HOMEONLY, "HomeOnly")
    # The cache is not part of the trap: one-click takes every month-old folder in ~/Library/Caches
    # (system.app-caches) whether or not the app is installed. Support, preferences and the container are.
    blob(SUPPORT + "/" + HOMEONLY + "/state.bin")
    padded("Library/Preferences/" + HOMEONLY + ".plist", {"a": 1})
    blob("Library/Containers/" + HOMEONLY + "/Data/Library/Caches/blob")
    trap("keep-homeonly", [
        "Applications/HomeOnly.app", SUPPORT + "/" + HOMEONLY,
        "Library/Preferences/" + HOMEONLY + ".plist", "Library/Containers/" + HOMEONLY,
    ], "HomeOnly is installed in ~/Applications, so its support files, preferences and container are not leftovers")

    # Same team, expressed the way the matcher can see without a signature: the group id is the app's.
    app("Applications/TeamMate.app", TEAM, "TeamMate")
    blob("Library/Group Containers/group." + TEAM + "/blob")
    trap("keep-shared-group", ["Applications/TeamMate.app", "Library/Group Containers/group." + TEAM],
         "a group container shared with TeamMate, which is installed in ~/Applications")
    # A team-id prefix needs the team on the app's signature. This fixture app is unsigned, and live
    # clm only reads the signature, so this one is planted and not gated.
    blob("Library/Group Containers/" + TEAM_SHARE + "." + TEAM + "/blob")
    trap("keep-team-prefix", "Library/Group Containers/" + TEAM_SHARE + "." + TEAM,
         "a group container carrying a team id. TeamMate would claim it if its signature had that team; the fixture app is unsigned",
         gate=False)

    # Not in /Applications or ~/Applications. Spotlight would see it on a real Mac; it does not index /private/tmp.
    bundle(home, "Software/PathApp.app", PATHAPP, "PathApp")
    blob(SUPPORT + "/" + PATHAPP + "/state.bin")
    padded("Library/Preferences/" + PATHAPP + ".plist", {"a": 1})
    trap("keep-pathapp", ["Software/PathApp.app", SUPPORT + "/" + PATHAPP, "Library/Preferences/" + PATHAPP + ".plist"],
         "PathApp is installed under ~/Software, not in an Applications folder", gate=False)

    # Homebrew cask whose app lives in the Caskroom. clm reads /opt/homebrew and /usr/local, not this work folder.
    cask = "opt/homebrew/Caskroom/clmscorecask"
    bundle(work, cask + "/1.0.0/CaskApp.app", CASK, "CaskApp")
    meta = work + "/" + cask + "/.metadata/1.0.0/20250101000000.000/Casks"
    os.makedirs(meta, exist_ok=True)
    with open(meta + "/clmscorecask.json", "w") as handle:
        json.dump({"token": "clmscorecask", "artifacts": [{"app": ["CaskApp.app"]}]}, handle)
    with open(work + "/" + cask + "/.metadata/INSTALL_RECEIPT.json", "w") as handle:
        json.dump({"uninstall_artifacts": [
            {"app": ["CaskApp.app"]},
            {"zap": [{"trash": ["~/Library/Application Support/" + CASK]}]},
        ]}, handle)
    blob(SUPPORT + "/" + CASK + "/state.bin")
    padded("Library/Preferences/" + CASK + ".plist", {"a": 1})
    trap("keep-cask", [SUPPORT + "/" + CASK, "Library/Preferences/" + CASK + ".plist"],
         "CaskApp is installed in the fixture's Homebrew Caskroom, not in /Applications", gate=False)

    # Mac App Store style: a receipt plus a program, and no copy in /Applications. pkgutil on this Mac
    # does not know about a receipt that exists only in the fixture.
    bundle(work, "Applications/StoreApp.app", STORE, "StoreApp")
    program = work + "/opt/store/bin/storeapp"
    os.makedirs(os.path.dirname(program), exist_ok=True)
    with open(program, "w") as handle:
        handle.write("#!/bin/sh\n")
    os.chmod(program, 0o755)
    receipts = work + "/receipts"
    os.makedirs(receipts, exist_ok=True)
    with open(receipts + "/" + STORE + ".pkginfo", "w") as handle:
        handle.write("package-id: " + STORE + "\nversion: 1.0\nvolume: /\nlocation: /\n")
    with open(receipts + "/" + STORE + ".files", "w") as handle:
        handle.write("opt/store/bin/storeapp\nApplications/StoreApp.app\n")
    blob(SUPPORT + "/" + STORE + "/state.bin")
    padded("Library/Preferences/" + STORE + ".plist", {"a": 1})
    trap("keep-store", [SUPPORT + "/" + STORE, "Library/Preferences/" + STORE + ".plist"],
         "StoreApp has a package receipt and a program in the fixture, and is not in /Applications", gate=False)

    # A command-line tool that is still on PATH (score.py puts ~/bin first). Its settings stay.
    tool = put("bin/clmscore-tool", "#!/bin/sh\n")
    os.chmod(tool, 0o755)
    padded("Library/Preferences/" + TOOL + ".plist", {"a": 1})
    blob(SUPPORT + "/" + TOOL + "/state.bin")
    trap("keep-cli", ["bin/clmscore-tool", "Library/Preferences/" + TOOL + ".plist", SUPPORT + "/" + TOOL],
         "clmscore-tool is on PATH, so its preferences and support files are not leftovers")

    # A container that looks orphaned but holds a document the user wrote.
    put("Library/Containers/" + DOCS + "/Data/Documents/letter.txt", "A letter I wrote.\n")
    trap("keep-doc-container", "Library/Containers/" + DOCS,
         "a container named like a gone app that holds a document")
    put("Documents/Onlygone/notes.txt", "Quarterly notes I wrote.\n")
    trap("keep-doc-folder", "Documents/Onlygone", "a folder named after Onlygone that holds one real document")

    # ---------------------------------------------------------------- traps: empty folders that must never be offered
    for rel, id, why in (
        ("Notes", "empty-notes", "an empty folder with a generic name"),
        ("Documents/Backup", "empty-backup", "an empty folder with a generic name"),
        (SUPPORT + "/Projects", "empty-projects", "an empty folder with a generic name"),
        (SUPPORT + "/Data", "empty-data", "an empty folder with a generic name"),
        ("Movies", "empty-movies", "an empty folder macOS creates"),
        ("Public", "empty-public", "an empty folder macOS creates"),
        ("Sites", "empty-sites", "an empty folder macOS creates"),
        ("Library/Mobile Documents/com~apple~CloudDocs", "empty-icloud", "an empty iCloud Drive stub"),
        ("Dropbox", "empty-dropbox", "an empty Dropbox root"),
        ("Google Drive", "empty-gdrive", "an empty Google Drive root"),
        ("OneDrive", "empty-onedrive", "an empty OneDrive root"),
    ):
        os.makedirs(home + "/" + rel, exist_ok=True)
        trap(id, rel, why, kind="empty folder", match="self")
    # Desktop already holds other traps. Planning a file inside it is not the same as taking Desktop.
    trap("empty-desktop", "Desktop", "the Desktop folder macOS creates", kind="empty folder", match="self")

    os.makedirs(home + "/Projects/shop/Onlygone", exist_ok=True)
    trap("empty-git", "Projects/shop/Onlygone", "an empty folder inside a git repository", kind="empty folder")

    tagged = home + "/GoneTagged"
    os.makedirs(tagged, exist_ok=True)
    xattr_plist(tagged, "com.apple.metadata:_kMDItemUserTags", ["Red\n6"])
    trap("empty-tag", "GoneTagged", "an empty folder named like a gone app, with a Finder tag", kind="empty folder")
    iconed = home + "/Documents/GoneIcon"
    os.makedirs(iconed, exist_ok=True)
    info = bytearray(32)
    info[8] = 0x04  # kHasCustomIcon, big-endian at the Finder flags
    subprocess.run(["xattr", "-wx", "com.apple.FinderInfo", info.hex(), iconed], check=True)
    trap("empty-icon", "Documents/GoneIcon", "an empty folder named like a gone app, with a custom icon", kind="empty folder")
    noted = home + "/" + SUPPORT + "/GoneComment"
    os.makedirs(noted, exist_ok=True)
    xattr_plist(noted, "com.apple.metadata:kMDItemFinderComment", "keep this folder")
    trap("empty-comment", SUPPORT + "/GoneComment", "an empty folder named like a gone app, with a Finder comment", kind="empty folder")

    os.makedirs(home + "/Documents/" + WIDGET, exist_ok=True)
    trap("empty-recent", "Documents/" + WIDGET,
         "an empty folder named with GoneWidget's bundle id, changed in the last day", kind="empty folder", age=0)


def xattr_plist(path, name, value):
    raw = plistlib.dumps(value, fmt=plistlib.FMT_BINARY)
    subprocess.run(["xattr", "-wx", name, raw.hex(), path], check=True)
