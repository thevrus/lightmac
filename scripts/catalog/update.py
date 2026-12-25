#!/usr/bin/env python3
"""Writes Catalog/categories.json and the icons in Catalog/icons from files already on disk. Fetches nothing.

  cask.json  https://formulae.brew.sh/api/cask.json
  installs   https://formulae.brew.sh/api/analytics/cask-install/30d.json
  caskflow   https://github.com/alielsokary/CaskFlow, categories.json (MIT)
  icons      a checkout of its `icons` branch (MIT)

  python3 -I scripts/catalog/update.py <cask.json> <installs.json> <categories.json> <icons dir>

Every app of Homebrew's list that has an icon there gets one; a file no app is named after is left alone. Icons already in
Catalog/icons stay as they are. macOS only: `sips` makes the small copies, and refuses what is not a picture.
"""
import collections
import concurrent.futures
import json
import pathlib
import re
import subprocess
import sys

# Our id and title for each of CaskFlow's categories, in title order. "other" is left out: it names nothing.
CATEGORIES = [
    ("ai", "AI", "ai"),
    ("browsers", "Browsers", "browsers"),
    ("cloud", "Cloud Storage", "cloudStorage"),
    ("communication", "Communication", "communication"),
    ("developer-tools", "Developer Tools", "developerTools"),
    ("education", "Education & Science", "scienceEducation"),
    ("finance", "Finance", "financeCrypto"),
    ("games", "Games", "games"),
    ("design", "Graphics & Design", "designGraphics"),
    ("menu-bar", "Menu Bar", "menuBar"),
    ("music", "Music & Audio", "audioMusic"),
    ("office", "Office", "officeTools"),
    ("productivity", "Productivity", "productivity"),
    ("security", "Security & Privacy", "securityPrivacy"),
    ("utilities", "Utilities", "utilities"),
    ("video", "Video", "videoMedia"),
    ("wallpapers", "Wallpapers", "screensaverWallpaper"),
]
# Where we disagree with CaskFlow.
FIXES = {"mysqlworkbench": "developerTools"}
# The commit of the `icons` branch the shipped icons are from.
ICONS = "4199b0d9ddfe5f31d2af87c56aa66cc3671a15df"
# The largest icon on screen is 96 points.
PIXELS = 192


def main(cask_file, installs_file, categories_file, icons_dir):
    catalog = pathlib.Path(__file__).resolve().parents[2] / "Catalog"
    load = lambda path: json.loads(pathlib.Path(path).read_text())
    apps = {
        c["token"]
        for c in load(cask_file)
        if not c["deprecated"] and not c["disabled"] and not c["token"].startswith("font-")
        # Parts of an app, not apps.
        and "language-pack" not in c["token"] and c["token"] != "microsoft-auto-update"
    }
    installs = collections.Counter()
    for item in load(installs_file)["items"]:
        installs[item["cask"]] += int(item["count"].replace(",", ""))

    known = load(categories_file)["tokenToCategory"]
    out = []
    for ours, title, theirs in CATEGORIES:
        tokens = [t for t, c in known.items() if t in apps and FIXES.get(t, c["primary"]) == theirs]
        category = {"id": ours, "title": title, "tokens": sorted(tokens)}
        # Nearly every AI app is something else first, so AI is the one category that counts second places.
        if theirs == "ai":
            category["also"] = sorted(t for t, c in known.items() if t in apps and t not in tokens and "ai" in c["secondary"])
        out.append(category)
    text = ",\n".join("    " + json.dumps(c, ensure_ascii=False) for c in out)
    (catalog / "categories.json").write_text('{\n  "version": 1,\n  "categories": [\n' + text + "\n  ]\n}\n")

    source, target = pathlib.Path(icons_dir), catalog / "icons"
    commit = subprocess.run(["git", "-C", source, "rev-parse", "HEAD"], check=True, capture_output=True, text=True).stdout.strip()
    if commit != ICONS:
        sys.exit(f"the icons are at {commit}, not {ICONS}")
    todo = [t for t in sorted(apps) if (source / f"{t}.png").is_file() and not (target / f"{t}.heic").exists()]

    def shrink(token):
        picture, small = source / f"{token}.png", target / f"{token}.heic"
        if picture.read_bytes()[:8] == b"\x89PNG\r\n\x1a\n":
            subprocess.run(
                ["sips", "-Z", str(PIXELS), "-s", "format", "heic", "-s", "formatOptions", "70", str(picture), "--out", str(small)],
                capture_output=True)
            made = subprocess.run(["sips", "-g", "pixelWidth", str(small)], capture_output=True, text=True).stdout
            if re.search(r"pixelWidth: [1-9]", made):
                return None
        small.unlink(missing_ok=True)
        return token

    with concurrent.futures.ThreadPoolExecutor(8) as pool:
        bad = [t for t in pool.map(shrink, todo) if t]
    for c in out:
        tokens = c["tokens"] + c.get("also", [])
        print(len(tokens), c["title"], sorted(tokens, key=lambda t: -installs[t])[:14])
    print(f"{len(todo) - len(bad)} icons added, {len(bad)} not pictures: {bad}")


if __name__ == "__main__":
    if len(sys.argv) != 5:
        sys.exit(__doc__)
    main(*sys.argv[1:])
