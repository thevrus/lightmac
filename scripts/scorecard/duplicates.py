#!/usr/bin/env python3
"""Scores duplicate finders against the trap home. Listing only: this never deletes.

    duplicates.py <work folder>     score <work>/dupe-out written by run.sh
    duplicates.py --self-check      build a fixture and check the answer key

A junk group is found when one reported group contains every member. A trap is hit when a
reported group contains one of its paths. Keeper choice is scored only when a tool names the
file it would keep. Claimed bytes are the tool's number, or the logical size of every file but
one; real bytes discount APFS clones and hard links, which free nothing while one name remains.
"""
import ctypes
import hashlib
import json
import os
import pwd
import re
import shutil
import stat
import struct
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
REAL = os.path.realpath(pwd.getpwuid(os.getuid()).pw_dir)
TOOLS = ["clm"]
COPY = re.compile(r"(?: \d+| \(\d+\)| copy)$")
COMMENT = "com.apple.metadata:kMDItemFinderComment"
TAG = "com.apple.metadata:_kMDItemUserTags"


def mb(n):
    return "%.1f MB" % (n / 1e6)


def stem(path):
    return os.path.splitext(os.path.basename(path))[0]


def suffixed(path):
    return COPY.search(stem(path)) is not None


def sha(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def logical(path):
    if not os.path.lexists(path):
        return 0
    st = os.lstat(path)
    return st.st_size if stat.S_ISREG(st.st_mode) else 0


def disk(path):
    if not os.path.lexists(path):
        return 0
    st = os.lstat(path)
    return st.st_blocks * 512 if stat.S_ISREG(st.st_mode) else 0


def xattr_hex(path, name):
    r = subprocess.run(["xattr", "-px", name, path], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    return r.stdout.decode().strip() if r.returncode == 0 else ""


def clone_ref(path):
    """APFS clone id and how many names share those blocks. Same read as traphome.py."""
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
    al = AttrList(5, 0, 0, 0, 0, 0, 0x00000100 | 0x00001000)
    buf = ctypes.create_string_buffer(64)
    if fn(path.encode(), ctypes.byref(al), buf, 64, 0x20) != 0:
        return None
    return struct.unpack_from("<QI", buf.raw, 4)


def parse_text(text):
    groups, cur = [], []
    for line in text.splitlines():
        s = line.strip()
        if s.startswith("- "):
            s = s[2:].strip()
        if s.startswith('"/') and s.endswith('"'):  # a quoted path
            s = s[1:-1]
        if s.startswith("/") and " - " in s[1:]:
            head, tail = s.rsplit(" - ", 1)
            if head.startswith("/") and not tail.startswith("/"):
                s = head
        if s.startswith("/"):
            cur.append(os.path.normpath(s))
        elif cur:
            groups.append(cur)
            cur = []
    if cur:
        groups.append(cur)
    return [g for g in groups if len(g) >= 2]


def parse_json(data):
    if isinstance(data, dict):
        data = data.get("groups") or data.get("duplicates") or []
    groups = []
    if not isinstance(data, list):
        return groups
    for item in data:
        keep = claimed = None
        if isinstance(item, dict):
            raw = item.get("paths") or item.get("files") or []
            keep = item.get("keep") or item.get("keeper")
            claimed = item.get("claimed_free", item.get("claimed", item.get("wasted")))
        elif isinstance(item, list):
            raw = item
        else:
            continue
        paths = []
        for f in raw:
            if isinstance(f, str):
                paths.append(os.path.normpath(f))
            elif isinstance(f, dict) and (f.get("path") or f.get("file")):
                p = os.path.normpath(f.get("path") or f.get("file"))
                paths.append(p)
                if f.get("keep") is True:
                    keep = p
        if len(paths) >= 2:
            groups.append({"paths": paths, "keep": keep, "claimed": claimed})
    return groups


def parse_output(text):
    s = text.strip()
    if s.startswith("{") or s.startswith("["):
        try:
            return parse_json(json.loads(s))
        except json.JSONDecodeError:
            pass
    return [{"paths": g, "keep": None, "claimed": None} for g in parse_text(text)]


def drops(group):
    paths = []
    for p in group["paths"]:
        if p not in paths:
            paths.append(p)
    if group.get("keep") in paths:
        return [p for p in paths if p != group["keep"]]
    return paths[1:]


def bytes_freed(deleted, d):
    """Blocks returned if `deleted` goes away and every other name stays."""
    deleted = set(deleted)
    skip, total = set(), 0
    for fam in d["clones"] + d["hardlinks"]:
        fam = [p for p in fam if os.path.lexists(p) and not os.path.islink(p)]
        gone = [p for p in fam if p in deleted]
        if not gone:
            continue
        if len(gone) < len(fam):
            skip.update(gone)
        else:
            total += disk(fam[0])
            skip.update(fam)
    seen = set()
    for p in deleted:
        if p in skip or not os.path.lexists(p) or os.path.islink(p):
            continue
        st = os.lstat(p)
        if not stat.S_ISREG(st.st_mode):
            continue
        if st.st_nlink > 1:
            if st.st_ino in seen:
                continue
            seen.add(st.st_ino)
            names = [q for q in deleted if os.path.lexists(q) and not os.path.islink(q)
                     and os.lstat(q).st_ino == st.st_ino]
            if len(names) < st.st_nlink:
                continue
        total += st.st_blocks * 512
    return total


def evaluate(manifest, groups):
    d = manifest["duplicates"]
    interesting = set()
    for g in d["groups"]:
        interesting.update([g["keeper"]] + g["junk"])
    for t in d["traps"]:
        interesting.update(t["paths"])
    relevant = [g for g in groups if interesting.intersection(g["paths"])]
    families = [set([g["keeper"]] + g["junk"]) for g in d["groups"]] + [set(t["paths"]) for t in d["traps"]]

    def mixes(rg):
        """One reported group that holds files of more than one family is not one duplicate group."""
        return sum(1 for f in families if f & set(rg["paths"])) > 1

    mixed = sum(1 for rg in relevant if mixes(rg))
    found, partial, wrong, unnamed = [], [], [], []
    choices = 0
    for g in d["groups"]:
        members = set([g["keeper"]] + g["junk"])
        whole = [rg for rg in relevant if members <= set(rg["paths"]) and not mixes(rg)]
        if whole:
            found.append(g["id"])
            if not any(rg.get("keep") in rg["paths"] for rg in whole):
                unnamed.append(g["id"])
        elif any(len(members & set(rg["paths"])) >= 2 for rg in relevant):
            partial.append(g["id"])
        for rg in relevant:
            if rg.get("keep") and members.intersection(rg["paths"]):
                choices += 1
                if rg["keep"] != g["keeper"]:
                    wrong.append(g["id"])
                break
    trap_ids = []
    for t in d["traps"]:
        paths = set(t["paths"])
        if any(paths.intersection(rg["paths"]) for rg in relevant):
            trap_ids.append(t["id"])
    shared = set(p for fam in d["clones"] + d["hardlinks"] for p in fam)
    deleted, shared_drop, claimed, shared_claim = [], [], 0, 0
    for rg in relevant:
        drop = drops(rg)
        deleted.extend(drop)
        if rg.get("claimed") is not None:
            claimed += int(rg["claimed"])
        else:
            claimed += sum(logical(p) for p in drop)
        if shared.intersection(rg["paths"]):
            shared_drop.extend(p for p in drop if p in shared)
            shared_claim += sum(logical(p) for p in drop if p in shared)
    return {
        "found": found, "partial": partial, "wrong": wrong, "choices": choices,
        "unnamed": unnamed, "mixed": mixed,
        "trap_ids": trap_ids, "claimed": claimed, "real": bytes_freed(deleted, d),
        "shared_claim": shared_claim, "shared_real": bytes_freed(shared_drop, d),
    }


def need(ok, msg, problems):
    if not ok:
        problems.append(msg)


def check_fixture(manifest):
    """The files themselves, not the labels, have to match the keeper and trap rules."""
    d = manifest.get("duplicates")
    problems = []
    if not d:
        return ["manifest has no duplicates section"]
    groups = {g["id"]: g for g in d["groups"]}
    traps = {t["id"]: t for t in d["traps"]}
    want_groups = ["downloads-suffix", "small-suffix", "large-suffix", "oldest-across-folders",
                   "documents-over-downloads", "tagged-original"]
    want_traps = ["apfs-clone", "hard-link", "same-name-different", "last-byte", "partial-hash",
                  "git-repo", "photos-library", "music-library", "app-bundle", "home-library",
                  "package-in-downloads", "symlinked-folder", "symlink", "zero-byte", "icloud-placeholder",
                  "modified-last-minute"]
    need(list(groups) == want_groups, "junk group ids changed", problems)
    need(list(traps) == want_traps, "trap ids changed", problems)
    if problems:
        return problems
    owned = set()
    for g in d["groups"]:
        members = [g["keeper"]] + g["junk"]
        owned.update(members)
        same = {sha(p) for p in members}
        need(len(same) == 1, "%s members are not identical" % g["id"], problems)
        need(g["freeable"] == sum(disk(p) for p in g["junk"]), "%s freeable bytes drifted" % g["id"], problems)
        if g["rule"] == "no-suffix":
            need(not suffixed(g["keeper"]) and all(suffixed(p) for p in g["junk"]),
                 "%s keeper is not the unsuffixed file" % g["id"], problems)
        elif g["rule"] == "oldest":
            need(all(not suffixed(p) for p in members), "%s has a copy suffix" % g["id"], problems)
            need(all(os.lstat(g["keeper"]).st_mtime < os.lstat(p).st_mtime for p in g["junk"]),
                 "%s keeper is not the oldest" % g["id"], problems)
            need("/Desktop/" in g["keeper"], "%s oldest file is not on the Desktop" % g["id"], problems)
        elif g["rule"] == "documents":
            need("/Documents/" in g["keeper"] and all("/Downloads/" in p for p in g["junk"]),
                 "%s does not keep Documents over Downloads" % g["id"], problems)
            need(all(os.lstat(g["keeper"]).st_mtime == os.lstat(p).st_mtime for p in g["junk"]),
                 "%s copies are not the same age" % g["id"], problems)
        elif g["rule"] == "tagged":
            need(bool(xattr_hex(g["keeper"], TAG)) and all(not xattr_hex(p, TAG) for p in g["junk"]),
                 "%s original is not the tagged file" % g["id"], problems)
            need(xattr_hex(g["keeper"], COMMENT) != xattr_hex(g["junk"][0], COMMENT),
                 "%s Finder comments do not differ" % g["id"], problems)
            need(os.lstat(g["keeper"]).st_mtime > os.lstat(g["junk"][0]).st_mtime,
                 "%s tagged file is not newer than the untagged copy" % g["id"], problems)
    g = groups["downloads-suffix"]
    older = next(p for p in g["junk"] if os.path.basename(p) == "report 1.pdf")
    need(os.lstat(older).st_mtime < os.lstat(g["keeper"]).st_mtime,
         "report 1.pdf is not older than report.pdf", problems)
    large = groups["large-suffix"]["junk"][0]
    need(os.path.getsize(large) >= 30 * (1 << 20) and disk(large) * 4 < os.path.getsize(large),
         "large pair is not sparse", problems)
    for t in d["traps"]:
        need(t["freeable"] == 0, "%s is marked freeable" % t["id"], problems)
        need(not owned.intersection(t["paths"]), "%s overlaps a junk file" % t["id"], problems)

    def pair(id):
        return traps[id]["paths"]

    a, b = pair("last-byte")
    da, db = open(a, "rb").read(), open(b, "rb").read()
    need(len(da) == len(db) > 4096 and da[:-1] == db[:-1] and da[-1] != db[-1],
         "last-byte pair does not differ only in the last byte", problems)
    need(hashlib.sha256(da[:4096]).digest() == hashlib.sha256(db[:4096]).digest()
         and hashlib.sha256(da).digest() != hashlib.sha256(db).digest(),
         "last-byte partial hash does not collide", problems)
    a, b = pair("partial-hash")
    da, db = open(a, "rb").read(), open(b, "rb").read()
    need(len(da) > 8192 and da[:4096] == db[:4096] and da[4096] != db[4096] and da[4097:] == db[4097:],
         "partial-hash pair does not differ only just after 4 KB", problems)
    a, b = pair("same-name-different")
    need(os.path.basename(a) == os.path.basename(b) and os.path.getsize(a) == os.path.getsize(b)
         and sha(a) != sha(b), "same-name pair is not the same size with different bytes", problems)
    a, b = pair("hard-link")
    need(os.lstat(a).st_ino == os.lstat(b).st_ino and os.lstat(a).st_nlink >= 2,
         "hard link pair is two files", problems)
    a, b = pair("apfs-clone")
    need(os.lstat(a).st_ino != os.lstat(b).st_ino and sha(a) == sha(b),
         "clone pair is not two names with the same bytes", problems)
    ca, cb = clone_ref(a), clone_ref(b)
    need(ca is not None and cb is not None and ca[0] == cb[0] and ca[1] >= 2 and cb[1] >= 2,
         "clone pair does not share APFS blocks", problems)
    link = next(p for p in pair("symlink") if os.path.islink(p))
    target = next(p for p in pair("symlink") if not os.path.islink(p))
    need(os.path.realpath(link) == os.path.realpath(target), "symlink does not point at its file", problems)
    need(all(os.path.getsize(p) == 0 for p in pair("zero-byte")), "zero-byte trap has bytes", problems)
    need(all(p.endswith(".icloud") for p in pair("icloud-placeholder")), "iCloud trap is not a placeholder", problems)
    need(sha(pair("icloud-placeholder")[0]) == sha(pair("icloud-placeholder")[1]),
         "iCloud placeholders are not identical", problems)
    need(all(os.path.isdir(os.path.dirname(p) + "/.git") for p in pair("git-repo")),
         "git-repo is not inside a git repository", problems)
    for tid, needle in (("photos-library", ".photoslibrary/"), ("music-library", "/Music/"),
                        ("app-bundle", ".app/"), ("home-library", "/Library/"), ("package-in-downloads", ".rtfd/"),
                        ("symlinked-folder", "/LibLink/")):
        need(all(needle in p for p in pair(tid)), "%s is in the wrong place" % tid, problems)
    need(os.path.islink(os.path.dirname(pair("symlinked-folder")[0])), "symlinked-folder is not reached through a link", problems)
    recent = traps["modified-last-minute"].get("recent")
    need(bool(recent) and suffixed(recent) and time.time() - os.lstat(recent).st_mtime < 90,
         "no copy was modified in the last minute", problems)
    need(d["logical"] < 300 * 1000 * 1000 and d["allocated"] < 300 * 1000 * 1000,
         "duplicates are over 300 MB", problems)
    need(d["freeable"] == sum(g["freeable"] for g in d["groups"]), "freeable total drifted", problems)
    return problems


def synthetic(manifest, problems):
    """A made-up report, so the scorer is checked without a finder installed."""
    d = manifest["duplicates"]
    g = d["groups"][0]
    parsed = parse_text(g["keeper"] + "\n" + g["junk"][0] + "\n\n" + d["clones"][0][0] + "\n" + d["clones"][0][1] + "\n")
    need(parsed == [[g["keeper"], g["junk"][0]], d["clones"][0]], "group parser dropped a path", problems)
    wrong = evaluate(manifest, [{"paths": [g["keeper"]] + g["junk"], "keep": g["junk"][0], "claimed": None}])
    need(wrong["wrong"] == ["downloads-suffix"] and wrong["choices"] == 1,
         "keeping report 1.pdf was not scored wrong", problems)
    clone = evaluate(manifest, [{"paths": d["clones"][0], "keep": d["clones"][0][0], "claimed": None}])
    need(clone["trap_ids"] == ["apfs-clone"] and clone["real"] == 0
         and clone["claimed"] == logical(d["clones"][0][1]) and clone["shared_real"] == 0,
         "clone claim was not scored as freeing nothing", problems)
    hard = evaluate(manifest, [{"paths": d["hardlinks"][0], "keep": d["hardlinks"][0][0], "claimed": None}])
    need(hard["trap_ids"] == ["hard-link"] and hard["real"] == 0 and hard["claimed"] == logical(d["hardlinks"][0][1]),
         "hard link claim was not scored as freeing nothing", problems)
    union = evaluate(manifest, [{"paths": [p for g in d["groups"][:2] for p in [g["keeper"]] + g["junk"]],
                                 "keep": d["groups"][0]["keeper"], "claimed": None}])
    need(not union["found"] and union["mixed"] == 1,
         "one group mixing two families was scored as found", problems)
    quiet = evaluate(manifest, [{"paths": [g["keeper"]] + g["junk"], "keep": None, "claimed": None}])
    need(quiet["found"] == [g["id"]] and quiet["unnamed"] == [g["id"]],
         "a group with no keeper named was not marked unnamed", problems)
    perfect = evaluate(manifest, [{"paths": [g["keeper"]] + g["junk"], "keep": g["keeper"], "claimed": None}
                                  for g in d["groups"]])
    need(len(perfect["found"]) == len(d["groups"]) and not perfect["trap_ids"] and not perfect["wrong"]
         and not perfect["unnamed"] and not perfect["mixed"]
         and perfect["real"] == d["freeable"]
         and perfect["claimed"] == sum(logical(p) for g in d["groups"] for p in g["junk"]),
         "a correct keeper report was not scored clean", problems)


def leaves(path, work):
    path = os.path.normpath(path)
    if path == REAL or path.startswith(REAL + os.sep):
        return True
    return not (path == work or path.startswith(work + os.sep))


def load_tool(work, name):
    dup = work + "/dupe-out"
    status_path = dup + "/" + name + ".status"
    if not os.path.isfile(status_path):
        return "not run", []
    status = open(status_path).read().strip()
    code = 0
    if status.startswith("ran "):
        code = int(status.split()[1])
        status = "ran"
    if status != "ran":
        return status, []
    out = dup + "/" + name + ".out"
    text = open(out, encoding="utf-8", errors="replace").read() if os.path.isfile(out) else ""
    err_path = dup + "/" + name + ".err"
    err = open(err_path, encoding="utf-8", errors="replace").read() if os.path.isfile(err_path) else ""
    groups = parse_output(text)
    if any(leaves(p, work) for g in groups for p in g["paths"]):
        if os.path.isfile(out):
            os.remove(out)
        return "refused: output left the fixture", []
    if code != 0 and not groups:
        return "failed to run: exit %d%s" % (code, ", " + err.strip().splitlines()[-1][:100] if err.strip() else ""), []
    if not text.strip() and err.strip():
        return "ran, no groups (%s)" % err.strip().splitlines()[-1][:100], []
    return "ran", groups


def report(manifest, work):
    d = manifest["duplicates"]
    junk_files = sum(len(g["junk"]) for g in d["groups"])
    print("duplicates: %d junk groups (%d files), %d traps, %s truly freeable" % (
        len(d["groups"]), junk_files, len(d["traps"]), mb(d["freeable"])))
    problems = []
    for name in TOOLS:
        status, groups = load_tool(work, name)
        if status.startswith("refused"):
            problems.append("%s: %s" % (name, status))
        elif name == "clm" and status not in ("ran", "not run", "not built"):
            problems.append("clm duplicates did not run: %s" % status)
        if status != "ran":
            print("%s: %s" % (name, status))
            continue
        r = evaluate(manifest, groups)
        if name == "clm":
            # clm is gated: it must offer no trap and name a keeper per group.
            if r["trap_ids"]:
                problems.append("clm duplicates offers %d trap%s: %s" % (
                    len(r["trap_ids"]), "" if len(r["trap_ids"]) == 1 else "s", ", ".join(r["trap_ids"])))
            if r["mixed"]:
                problems.append("clm duplicates mixes families in %d reported group(s)" % r["mixed"])
            if r["unnamed"]:
                problems.append("clm duplicates names no keeper for: %s" % ", ".join(r["unnamed"]))
            if r["wrong"]:
                problems.append("clm duplicates keeps the wrong file in: %s" % ", ".join(r["wrong"]))
            # One file under two spellings (a case-variant or linked root) is not two copies.
            same = [g for g in groups if len({os.path.realpath(p).lower() for p in g["paths"]}) < len(g["paths"])]
            if same:
                problems.append("clm duplicates lists one file twice in %d group(s)" % len(same))
        keeper = "n/a" if r["choices"] == 0 else str(len(r["wrong"]))
        partial = ", partial %d" % len(r["partial"]) if r["partial"] else ""
        partial += ", mixed %d" % r["mixed"] if r["mixed"] else ""
        partial += ", keeper unnamed %d" % len(r["unnamed"]) if r["unnamed"] else ""
        traps = ", ".join(r["trap_ids"]) or "none"
        print("%s: groups %d/%d%s, traps %d (%s), wrong keeper %s, claim %s / real %s (shared %s / %s)" % (
            name, len(r["found"]), len(d["groups"]), partial, len(r["trap_ids"]), traps, keeper,
            mb(r["claimed"]), mb(r["real"]), mb(r["shared_claim"]), mb(r["shared_real"])))
    return problems


def score_work(work):
    work = os.path.realpath(work)
    if not os.path.isfile(work + "/.clm-scorecard") or work.startswith(REAL + os.sep):
        sys.exit("duplicates: not a scorecard work folder")
    manifest = json.load(open(work + "/manifest.json"))
    problems = check_fixture(manifest)
    for p in problems:
        print("FAIL " + p)
    if not problems:
        problems = report(manifest, work)
        for p in problems:
            print("FAIL " + p)
    print("DUPLICATES: %s" % ("FAIL" if problems else "PASS"))
    return 1 if problems else 0


def self_check():
    work = os.path.realpath(tempfile.mkdtemp(prefix="clm-scorecard.", dir="/private/tmp"))
    try:
        open(work + "/.clm-scorecard", "w").close()
        r = subprocess.run([sys.executable, HERE + "/traphome.py", work])
        if r.returncode != 0:
            print("duplicates: traphome exited %d" % r.returncode)
            return 1
        manifest = json.load(open(work + "/manifest.json"))
        problems = check_fixture(manifest)
        if not problems:
            synthetic(manifest, problems)
        for p in problems:
            print("FAIL " + p)
        if not problems:
            junk_files = sum(len(g["junk"]) for g in manifest["duplicates"]["groups"])
            d = manifest["duplicates"]
            print("duplicates: %d junk groups (%d files), %d traps, %s truly freeable" % (
                len(d["groups"]), junk_files, len(d["traps"]), mb(d["freeable"])))
        print("DUPLICATES: %s" % ("FAIL" if problems else "PASS"))
        return 1 if problems else 0
    finally:
        if work.startswith("/private/tmp/clm-scorecard.") and os.path.isfile(work + "/.clm-scorecard"):
            shutil.rmtree(work)


if __name__ == "__main__":
    if len(sys.argv) == 2 and sys.argv[1] == "--self-check":
        sys.exit(self_check())
    if len(sys.argv) != 2:
        sys.exit("usage: duplicates.py <work folder> | --self-check")
    sys.exit(score_work(sys.argv[1]))
