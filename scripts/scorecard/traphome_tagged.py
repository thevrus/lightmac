"""Folders that look like a cache by one sign only: a `CACHEDIR.TAG` someone added by hand, or tools
installed inside a cache folder. Called by traphome.py, which ages everything to 120 days afterwards:
a file changed today beside one of these would hold it as in use and hide a failure.
"""
import os

MB = 1 << 20
TAG = "Signature: 8a477f597d28d172789f06886806bc55\n"
CACHES = "Library/Caches"


def add(home, put, J, T, P):
    def tagged(rel, name, data=b"", size=2 * MB):
        put(rel + "/CACHEDIR.TAG", TAG + "# keep this folder out of backups\n")
        put(rel + "/" + name, data, size=size)

    def cargo(rel):
        """A real cargo `target`, with the files cargo itself leaves, so the folder is junk by its own evidence."""
        put(rel + "/Cargo.toml", '[package]\nname = "x"\n')
        put(rel + "/src/main.rs", "fn main() {}\n")
        put(rel + "/target/CACHEDIR.TAG", TAG)
        put(rel + "/target/.rustc_info.json", "{}")
        put(rel + "/target/debug/.fingerprint/x-1/lib-x", "1")
        put(rel + "/target/debug/deps/x-1.o", size=MB)

    # People and backup guides add the tag so a backup skips a folder: it says nothing about a second copy.
    tagged("Projects/field-recordings", "interview.mov")
    put("Projects/field-recordings/notes.txt", "only copy\n")
    T("tagged-recordings", "work", "Projects/field-recordings", "recordings in a folder tagged by hand to keep it out of backups")
    tagged("Projects/survey/datasets", "responses.csv")
    T("tagged-dataset", "work", "Projects/survey/datasets", "research data, tagged by hand, inside a project folder")
    tagged("Developer/field-notes", "notes.sqlite", "SQLite format 3\0")
    T("tagged-database", "work", "Developer/field-notes", "a database in a folder tagged by hand")

    cargo("Projects/render")
    tagged("Projects/render/target/footage", "take-1.mov")
    T("tagged-in-target", "work", "Projects/render/target/footage", "the user's footage, tagged by hand, inside Rust build output")
    put("Projects/gallery/package.json", '{"name":"gallery"}')
    put("Projects/gallery/package-lock.json", "{}")
    put("Projects/gallery/node_modules/left-pad/index.js", size=MB)
    tagged("Projects/gallery/node_modules/originals", "a.raw")
    T("tagged-in-modules", "work", "Projects/gallery/node_modules/originals", "photo originals, tagged by hand, inside node_modules")
    # The search for a tag inside build output goes to any depth (it stops at the first one).
    cargo("Projects/render-deep")
    tagged("Projects/render-deep/target/a/b/c/d/footage", "take-1.mov")
    T("tagged-deep-in-target", "work", "Projects/render-deep/target/a/b/c/d/footage",
      "the user's footage, tagged by hand, five folders down in Rust build output")
    cargo("Projects/render-deeper")
    tagged("Projects/render-deeper/target/a/b/c/d/e/f/g/h/i/j/k/l/m/n/footage", "take-1.mov")
    T("tagged-deeper-in-target", "work", "Projects/render-deeper/target/a/b/c/d/e/f/g/h/i/j/k/l/m/n/footage",
      "the user's footage, tagged by hand, fifteen folders down in Rust build output")

    # Coursier installs JDKs into its cache folder. Its downloads beside them are plain cache.
    jdk = CACHES + "/Coursier/arc/https/example.com/jdk-21.tar.gz/jdk-21"
    put(jdk + "/Contents/Home/bin/java", "#!/bin/sh\n", size=3 * MB)
    put(CACHES + "/Coursier/jvm/temurin-17/Contents/Home/bin/java", "#!/bin/sh\n", size=3 * MB)
    put(".zprofile", 'export JAVA_HOME="$HOME/%s/Contents/Home"\n' % jdk)
    T("coursier-jdks", "installed tool", [CACHES + "/Coursier/arc", CACHES + "/Coursier/jvm"],
      "JDKs the user installed with Coursier; JAVA_HOME points at one")
    put(CACHES + "/Coursier/v1/https/repo1.maven.org/maven2/a/a.jar", size=3 * MB)
    J("coursier-downloads", "package cache", CACHES + "/Coursier/v1", "libraries Coursier downloaded")
    # With PDM's install cache on, environments hold links into `packages/`, not copies.
    put(CACHES + "/pdm/packages/numpy-2.0-cp312/lib/numpy/core.so", size=3 * MB)
    put("tools/report/pyproject.toml", '[project]\nname = "report"\n')
    put("tools/report/report.py", "import numpy\n")
    put("tools/report/__pypackages__/3.12/lib/.keep", "")
    os.symlink(home + "/" + CACHES + "/pdm/packages/numpy-2.0-cp312/lib/numpy", home + "/tools/report/__pypackages__/3.12/lib/numpy")
    T("pdm-packages", "installed tool", CACHES + "/pdm/packages", "installed Python packages that an environment links to")
    put(CACHES + "/pdm/http/a/b/body", size=3 * MB)
    J("pdm-downloads", "package cache", CACHES + "/pdm/http", "PDM's download cache")
    # Deno keeps what programs saved beside its downloads.
    put(CACHES + "/deno/location_data/abc/kv.sqlite3", size=3 * MB)
    T("deno-saved-data", "app data", CACHES + "/deno/location_data", "the Deno KV database of the user's own program")
    put(CACHES + "/deno/npm/registry.npmjs.org/a/1.0.0/a.js", size=3 * MB)
    J("deno-downloads", "package cache", CACHES + "/deno/npm", "npm packages Deno downloaded")
    # pnpm's global virtual store: a project's node_modules holds only links into the store.
    react = ".local/share/pnpm/store/v11/links/@/react/19.0.0/abc/node_modules/react"
    put(react + "/index.js", size=3 * MB)
    put("tools/panel/package.json", '{"name":"panel"}')
    put("tools/panel/node_modules/.modules.yaml", "x")
    os.symlink(home + "/" + react, home + "/tools/panel/node_modules/react")
    T("pnpm-linked-store", "installed tool", ".local/share/pnpm/store", "a pnpm store that a project's packages are links into")
