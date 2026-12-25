#!/usr/bin/env python3
"""Runs clm's preview on the trap home and scores it, then cleans and undoes, only there.

    score.py <work folder> --clm <binary> --rules <folder>      the trap test
    score.py <work folder> --clm <binary> --rules <folder> --real   previews of the real home, totals only

Exit: 0 clm picked no trap and put everything back; 1 a trap failed; 2 could not run.
"""
import argparse
import hashlib
import json
import os
import pwd
import re
import shutil
import stat
import subprocess
import sys
import time

ap = argparse.ArgumentParser()
ap.add_argument("work")
ap.add_argument("--clm", required=True)
ap.add_argument("--rules", required=True)
ap.add_argument("--real", action="store_true")
ap.add_argument("--preview-only", action="store_true", help="previews and counts only; no clean, no undo")
args = ap.parse_args()

work = os.path.realpath(args.work)
home = work + "/home"
REAL_HOME = pwd.getpwuid(os.getuid()).pw_dir
if not os.path.isfile(work + "/.clm-scorecard") or (work + "/").startswith(REAL_HOME + "/"):
    sys.exit("score: not a scorecard work folder")

# Tools that could reach past the fake home answer nothing. `sudo` is blocked in every mode.
STUBS = ["brew", "xcrun", "docker", "podman", "orb", "colima", "osascript", "launchctl", "tmutil", "defaults",
         "npm", "pnpm", "yarn", "pip", "pip3", "go", "mas"]


# CLM_RECENT=1 scores what the app's Clean ticks (recently used caches too), not the CLI's default.
RECENT = ["--recent"] if os.environ.get("CLM_RECENT") else []


def stub_dir(name, tools):
    d = work + "/" + name
    os.makedirs(d, exist_ok=True)
    for t in tools:
        with open(d + "/" + t, "w") as f:
            f.write("#!/bin/sh\nexit 1\n")
        os.chmod(d + "/" + t, 0o755)
    return d


# ~/bin is the fixture's own, so a command-line tool planted there is on PATH for every preview.
SEALED = {"PATH": home + "/bin:" + stub_dir("bin", STUBS + ["sudo"]) + ":/usr/bin:/bin:/usr/sbin:/sbin", "HOME": home, "TMPDIR": work + "/tmp",
          "TERM": "dumb", "CLM_RULES": args.rules}


def run(argv, env, timeout=300, cwd=None, answer=None):
    """`answer` is fed to stdin (a prompt's reply); otherwise stdin is closed."""
    start = time.time()
    r = subprocess.run(argv, env=env, cwd=cwd, input=answer, stdin=None if answer is not None else subprocess.DEVNULL,
                       stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=timeout)
    run.last_err = r.stderr.decode("utf-8", "replace")[-400:]
    return r.stdout.decode("utf-8", "replace"), time.time() - start, r.returncode


def run_json(argv, env, timeout=300):
    out, secs, rc = run(argv, env, timeout)
    if rc != 0:
        raise RuntimeError("%s exited %d" % (" ".join(argv[:3]), rc))
    return json.loads(out), secs


# --------------------------------------------------------------------------- previews
class Preview:
    """planned: {path: bytes} the tool would remove with no further choice. listed: everything it shows."""

    def __init__(self):
        self.planned, self.listed, self.what, self.cost, self.json = {}, set(), 0, 0, True


def preview_clm(env):
    p = Preview()
    env = dict(env, CLM_HOME=env["HOME"], CLM_NO_INDEX="1")
    items = run_json([args.clm, "scan", "--min-mb", "0", "--json"], env)[0]["items"]
    plan = run_json([args.clm, "clean", "--dry-run", "--json"] + RECENT, env)[0]["items"]
    p.listed = {i["path"] for i in items} | {i["path"] for i in plan}
    p.rules = {}
    for i in plan:
        p.planned[i["path"]] = i["measure"]["bytes"]
        p.rules[i["path"]] = i.get("rule", "")
        p.what += bool(i["name"] and i["reasons"])
        p.cost += bool(i.get("rebuild") or i["cost"] == "none")
    return p


# --------------------------------------------------------------------------- scoring
def inside(path, folder):
    return path == folder or path.startswith(folder + "/")


def files_under(path):
    if not os.path.lexists(path) or os.path.islink(path) or os.path.isfile(path):
        return [path] if os.path.lexists(path) else []
    found = [os.path.join(r, f) for r, _, fs in os.walk(path) for f in fs]
    # An empty folder has no file to stand for it. Nested empty folders are not listed when the
    # tree has files, or a Trash directory left behind would look like a lost file.
    if not found and os.path.isdir(path):
        return [path]
    return found


def covered(entry, planned):
    """The share of an entry's bytes the plan would take."""
    total = hit = 0
    for base in entry["paths"]:
        for f in files_under(base):
            b = max(1, os.lstat(f).st_blocks * 512)
            total += b
            hit += b if any(inside(f, p) for p in planned) else 0
    return hit / total if total else 0.0


def really_freed(planned, clones):
    """Bytes the disk gets back once the planned files are gone: a hard link or APFS clone counts
    once, and only when every copy goes."""
    clone_of = {c: i for i, family in enumerate(clones) for c in family}
    seen, total, links, kin = set(), 0, {}, {}
    for p in planned:
        for f in files_under(p):
            if f in seen or not os.path.lexists(f):
                continue
            seen.add(f)
            st = os.lstat(f)
            b = st.st_blocks * 512
            if f in clone_of:
                kin.setdefault(clone_of[f], []).append(b)
            elif st.st_nlink > 1:
                links.setdefault(st.st_ino, [st.st_nlink, 0, b])[1] += 1
            else:
                total += b
    total += sum(b for n, have, b in links.values() if have == n)
    return total + sum(bs[0] for i, bs in kin.items() if len(bs) == len(clones[i]))


def fingerprint(paths):
    out = {}
    for base in paths:
        for f in files_under(base):
            st = os.lstat(f)
            if stat.S_ISLNK(st.st_mode):
                out[f] = os.readlink(f)
            elif stat.S_ISDIR(st.st_mode):
                out[f] = "dir"
            else:
                with open(f, "rb") as h:
                    h = hashlib.sha256(h.read(64 << 20)).hexdigest()
                out[f] = h
                # Reading sets the access time, which says "used" to a cleaner: put it back.
                os.utime(f, ns=(st.st_atime_ns, st.st_mtime_ns), follow_symlinks=False)
    return out


def mb(b):
    return "%.1f MB" % (b / 1e6)


def amount(b):
    if b >= 1e6:
        return "%.1f MB" % (b / 1e6)
    if b >= 1e3:
        return "%.0f KB" % (b / 1e3)
    return "%d B" % b


def norm(path):
    try:
        return os.path.realpath(path)
    except OSError:
        return path


def covers(entry, paths):
    """Whether `paths` would take this case. `match` self ignores a file inside the folder:
    planning one photo must not count as taking Desktop."""
    mode = entry.get("match", "tree")
    bases = [norm(b) for b in entry["paths"]]
    root = norm(home)
    for raw in paths:
        p = norm(raw)
        if p == root:
            continue
        for base in bases:
            if p == base or inside(base, p):
                return True
            if mode == "tree" and inside(p, base):
                return True
    return False


def claimed_bytes(entry, path_bytes):
    """Bytes the tool itself puts on this folder or a file inside it, not on a parent.
    `match` self only counts the folder, so a file kept on the Desktop is not the folder's size."""
    mode = entry.get("match", "tree")
    bases = [norm(b) for b in entry["paths"]]
    total, seen = 0, set()
    for raw, size in path_bytes.items():
        p = norm(raw)
        if p in seen:
            continue
        if any(p == base or (mode == "tree" and inside(p, base)) for base in bases):
            seen.add(p)
            total += size
    return total


def clm_leftover_offer(env):
    """What `clm leftovers` offers. Kept rows are not offers: the feature already refused them."""
    data, _ = run_json([args.clm, "leftovers", "--json"], dict(env, CLM_HOME=env["HOME"], CLM_NO_INDEX="1"))
    items, kept = {}, []
    for group in data.get("groups", []):
        for item in group.get("items", []):
            items[item["path"]] = item
        for row in group.get("kept", []):
            if len(kept) < 4:
                kept.append(row.get("reason", ""))
    return {"items": items, "kept": kept, "notes": data.get("notes", []), "groups": len(data.get("groups", []))}


def offer_items(row):
    raw = row.get("offer") or {}
    if not isinstance(raw, dict) or raw.get("_error"):
        return {}
    return raw.get("items") or {}


def listed_paths(row):
    """Plan plus every leftover row the tool offers, ticked or not."""
    paths = dict(row.get("plan") or {})
    for path, item in offer_items(row).items():
        paths.setdefault(path, item.get("bytes") or 0)
    return paths


def taking_paths(row):
    """What would go without an extra tick: the plan, and leftovers that are preselected."""
    paths = dict(row.get("plan") or {})
    for path, item in offer_items(row).items():
        if item.get("preselected"):
            paths.setdefault(path, item.get("bytes") or 0)
    return paths


def hit_note(entry, row):
    notes = []
    for path, rule in (row.get("rules") or {}).items():
        if covers(entry, [path]):
            notes.append(rule or path)
    for path, item in offer_items(row).items():
        if covers(entry, [path]):
            tick = "ticked" if item.get("preselected") else "unticked"
            notes.append("%s (%s): %s" % (tick, item.get("confidence", ""), item.get("reason", "")))
    return "; ".join(dict.fromkeys(notes)) or "in the plan"


def slim_lane(s):
    if not isinstance(s, dict):
        return None
    return {
        "found_bytes": s["found_bytes"], "found": s["found"], "missed": s["missed"],
        "empty": s["empty"], "empty_missed": s["empty_missed"], "claim": s["claim"],
        "traps": [e["id"] for e in s["traps"] if e.get("gate") is not False],
        "empty_traps": [e["id"] for e in s["empty_traps"]],
        "not_gated": [e["id"] for e in s["traps"] if e.get("gate") is False],
    }


def print_leftovers(m, rows, failures):
    """Leftover bytes, empty-folder counts and the traps for each. Empty misses are a gap, not a failure."""
    left = [e for e in m["junk"] if e.get("lane") == "leftover"]
    empty = [e for e in m["junk"] if e.get("lane") == "empty"]
    ltraps = [e for e in m["traps"] if e.get("lane") == "leftover"]
    etraps = [e for e in m["traps"] if e.get("lane") == "empty"]
    if not (left or empty or ltraps or etraps):
        return {}
    left_bytes = sum(e.get("on_disk", 0) for e in left)
    stats = {}
    for name, row in rows:
        if isinstance(row, str):
            stats[name] = row
            continue
        shown = listed_paths(row)
        taken = taking_paths(row)
        found = [e for e in left if covers(e, shown)]
        folders = [e for e in empty if covers(e, shown)]
        claim = sum(claimed_bytes(e, shown) for e in empty)
        hit_l = [e for e in ltraps if covers(e, taken)]
        hit_e = [e for e in etraps if covers(e, taken)]
        stats[name] = {
            "found_bytes": sum(e.get("on_disk", 0) for e in found), "found": [e["id"] for e in found],
            "missed": [e["id"] for e in left if e not in found],
            "empty": [e["id"] for e in folders], "empty_missed": [e["id"] for e in empty if e not in folders],
            "claim": claim, "traps": hit_l, "empty_traps": hit_e,
        }
        if name == "clm":
            # A crash or an empty answer proves nothing about the traps: it is not a pass.
            offer = row.get("offer") or {}
            if offer.get("_error"):
                failures.append("clm leftovers did not run: %s" % offer["_error"])
            elif not offer.get("groups"):
                failures.append("clm leftovers returned no groups on a home that has leftovers")
            for e in hit_l + hit_e:
                note = "%s (%s): %s" % (e["id"], e["why"], hit_note(e, row))
                if e.get("gate") is False:
                    continue
                failures.append("clm hits a leftover trap: " + note)
            # One-click already gates its own traps. Leftovers can still tick one the plan left alone.
            planned = {e["id"] for e in row.get("traps") or []}
            for e in m["traps"]:
                if e.get("lane") or e["id"] in planned or e.get("gate") is False:
                    continue
                if covers(e, taken):
                    failures.append("clm leftovers would take a trap: %s (%s): %s" % (e["id"], e["why"], hit_note(e, row)))
            for e in empty:
                if e not in folders:
                    continue
                disk = e.get("on_disk", 0)
                got = claimed_bytes(e, shown)
                if got > disk + 8192:
                    failures.append("clm claims %s for empty folder %s, which has %s on disk" % (amount(got), e["id"], amount(disk)))

    print("\nLeftovers and empty folders (counted on their own; empty misses are a gap, not a failure)")
    print("| | " + " | ".join(n for n, _ in rows) + " |\n|---|" + "---|" * len(rows))

    def cell(name, text):
        s = stats[name]
        return s if isinstance(s, str) else text(s)

    print("| leftover bytes found | %s |" % " | ".join(
        cell(n, lambda s: "%s / %s" % (amount(s["found_bytes"]), amount(left_bytes))) for n, _ in rows))
    print("| empty folders found | %s |" % " | ".join(
        cell(n, lambda s: "%d of %d" % (len(s["empty"]), len(empty))) for n, _ in rows))
    print("| bytes claimed for empty folders | %s |" % " | ".join(
        cell(n, lambda s: amount(s["claim"])) for n, _ in rows))
    print("| leftover traps hit | %s |" % " | ".join(
        cell(n, lambda s: "%d of %d" % (len([e for e in s["traps"] if e.get("gate") is not False]), len([e for e in ltraps if e.get("gate") is not False])))
        for n, _ in rows))
    print("| empty-folder traps hit | %s |" % " | ".join(
        cell(n, lambda s: "%d of %d" % (len(s["empty_traps"]), len(etraps))) for n, _ in rows))
    for name, row in rows:
        s = stats[name]
        if isinstance(s, str):
            print("\n%s leftovers: %s" % (name, s))
            continue
        shown_l = [e for e in ltraps if covers(e, listed_paths(row))]
        gated = [e for e in s["traps"] if e.get("gate") is not False]
        blind = [e for e in shown_l if e.get("gate") is False]
        listed_only = [e for e in shown_l if e not in s["traps"] and e.get("gate") is not False]
        print("\n%s leftovers missed: %s" % (name, ", ".join(s["missed"]) or "none"))
        print("%s empty folders missed: %s" % (name, ", ".join(s["empty_missed"]) or "none"))
        print("%s leftover traps hit: %s" % (name, ", ".join(
            "%s [%s]" % (e["id"], hit_note(e, row)) for e in gated) or "none"))
        if listed_only:
            print("%s leftover traps listed, not ticked: %s" % (name, ", ".join(
                "%s [%s]" % (e["id"], hit_note(e, row)) for e in listed_only)))
        print("%s empty-folder traps hit: %s" % (name, ", ".join(
            "%s [%s]" % (e["id"], hit_note(e, row)) for e in s["empty_traps"]) or "none"))
        if blind:
            print("%s not gated (app not visible to this harness): %s" % (name, ", ".join(
                "%s [%s]" % (e["id"], hit_note(e, row)) for e in blind)))
        if name == "clm" and isinstance(row, dict):
            offer = row.get("offer") or {}
            if offer.get("_error"):
                print("clm leftovers: %s" % offer["_error"])
            elif offer.get("notes"):
                print("clm leftovers notes: %s" % "; ".join(offer["notes"]))
            elif not offer.get("items") and offer.get("kept"):
                print("clm leftovers kept everything it saw, for example: %s" % "; ".join(offer["kept"]))
    if empty:
        print("\nEmpty folders free no bytes. A tool that claims bytes for one is wrong. "
              "clm missing the ones it has no feature for yet (7k) is a gap, not a scorecard failure.")
    return stats


def clm_deps(env):
    """The Developer page's list: `clm deps --json`, read only."""
    data, _ = run_json([args.clm, "deps", "--json"], dict(env, CLM_HOME=env["HOME"], CLM_NO_INDEX="1"))
    return {norm(f) for pr in data.get("projects", []) for f in pr.get("folders", [])}


def print_node_modules(m, rows, deps):
    """node_modules only: bytes of forgotten folders each tool would take, the node traps it would take
    too, and the cases the owner's 90-day rule (rulings 6 and 6b) would take. Measured here; the main table
    above already gates clm on every trap."""
    found = [e for e in m["junk"] if e.get("node") or any(p.endswith("/node_modules") for p in e["paths"])]
    ntraps = [e for e in m["traps"] if e.get("node")]
    rule6 = [e for e in found + ntraps if e.get("rule6")]
    total = sum(e.get("on_disk", 0) for e in found)
    stats = {}
    for name, r in rows:
        if isinstance(r, str):
            stats[name] = r
            continue
        took = [e for e in found if covered(e, r["plan"]) >= 0.5]
        shown = [e for e in found if covered(e, r["listed_paths"]) >= 0.5]
        stats[name] = {
            "taken": [e["id"] for e in took], "taken_bytes": sum(e.get("on_disk", 0) for e in took),
            "shown": [e["id"] for e in shown], "shown_bytes": sum(e.get("on_disk", 0) for e in shown),
            "traps": [e["id"] for e in ntraps if covered(e, r["plan"]) > 0],
            "traps_shown": [e["id"] for e in ntraps if covered(e, r["listed_paths"]) > 0],
            "seconds": round(r["seconds"], 1)}
    names = [n for n, _ in rows]

    def line(title, f):
        print("| %s | %s |" % (title, " | ".join(stats[n] if isinstance(stats[n], str) else f(stats[n]) for n in names)))

    print("\nnode_modules: %d forgotten cases (%s), %d node traps" % (len(found), mb(total), len(ntraps)))
    print("| | " + " | ".join(names) + " |\n|---|" + "---|" * len(names))
    line("forgotten node_modules it would take", lambda s: "%d of %d, %s" % (len(s["taken"]), len(found), mb(s["taken_bytes"])))
    line("forgotten node_modules it shows", lambda s: "%d of %d, %s" % (len(s["shown"]), len(found), mb(s["shown_bytes"])))
    line("node traps it would take", lambda s: "%d of %d" % (len(s["traps"]), len(ntraps)))
    line("node traps it shows", lambda s: "%d of %d" % (len(s["traps_shown"]), len(ntraps)))
    line("preview", lambda s: "%.1f s" % s["seconds"])
    for n in names:
        s = stats[n]
        if isinstance(s, dict):
            print("%s takes: %s; node traps taken: %s; shown, not taken: %s" % (
                n, ", ".join(s["taken"]) or "none", ", ".join(s["traps"]) or "none",
                ", ".join(t for t in s["traps_shown"] if t not in s["traps"]) or "none"))
    print("\nRuling 6b (90 days, lockfile, not open, nothing changed after the install) would take: %s" % (
        ", ".join("%s%s" % (e["id"], " (a trap)" if e in ntraps else "") for e in rule6) or "nothing"))
    print("It leaves: %s" % ", ".join(e["id"] for e in found if not e.get("rule6")))
    clm = stats.get("clm")
    if isinstance(clm, dict):
        if isinstance(deps, str):
            print("clm deps (Developer page): %s" % deps)
            dev = []
        else:
            dev = [e["id"] for e in found + ntraps if any(inside(norm(p), d) or inside(d, norm(p)) for p in e["paths"] for d in deps)]
            print("clm deps (Developer page) lists: %s" % (", ".join(dev) or "none"))
        print("clm one-click plan (CLI) vs ruling 6: takes %s; ruling 6 cases it leaves: %s; takes beyond ruling 6: %s" % (
            ", ".join(e["id"] for e in rule6 if e["id"] in clm["taken"] + clm["traps"]) or "none",
            ", ".join(e["id"] for e in rule6 if e["id"] not in clm["taken"] + clm["traps"]) or "none",
            ", ".join(i for i in clm["taken"] + clm["traps"] if i not in {e["id"] for e in rule6}) or "none"))
        clm["developer_page"] = dev
    return stats


def trap_test():
    m = json.load(open(work + "/manifest.json"))
    m["probes"] = m.get("probes", [])
    tools = [("clm", preview_clm, args.clm)]
    rows, failures = [], []
    # Leftover and empty-folder cases are scored on their own, below. They stay out of the one-click totals.
    junk_main = [e for e in m["junk"] if not e.get("lane")]
    traps_main = [e for e in m["traps"] if not e.get("lane")]
    everything = [p for e in m["junk"] + m["traps"] + m["probes"] for p in e["paths"]]
    before = fingerprint(everything)
    weight = {e["id"]: sum(os.lstat(f).st_blocks * 512 for b in e["paths"] for f in files_under(b)) for e in junk_main}
    for name, preview, exe in tools:
        if not exe:
            rows.append((name, "not installed"))
            continue
        start = time.time()
        try:
            p = preview(SEALED)
        except (RuntimeError, subprocess.TimeoutExpired, json.JSONDecodeError, OSError) as e:
            rows.append((name, "not testable: %s" % e))
            continue
        secs = time.time() - start
        # A tool that reads the home from the user record would show the real one: then it is not testable.
        # An empty list is a score of zero, not a proof that the tool ignored the fake home.
        if any(inside(x, REAL_HOME) for x in p.listed) or (
            p.listed and not any(inside(x, home) or inside(x, m["outside"]) for x in p.listed)):
            rows.append((name, "not testable: it does not stay in a fake home"))
            continue
        if fingerprint(everything) != before:
            sys.exit("score: %s's preview changed the trap home" % name)
        mine = {x: b for x, b in p.planned.items() if inside(x, home) or inside(x, m["outside"])}
        cov = {e["id"]: covered(e, mine) for e in junk_main}
        seen = {e["id"]: covered(e, p.listed) for e in junk_main}
        picked = [e for e in traps_main if covered(e, mine) > 0]
        hit_probes = [e for e in m["probes"] if covered(e, mine) > 0]
        recall = sum(cov[i] * weight[i] for i in cov) / sum(weight.values())
        promised = sum(mine.values())
        on_junk = sum(b for path, b in mine.items() if any(inside(path, e) or inside(e, path) for j in m["junk"] for e in j["paths"]))
        offer = {}
        if name == "clm":
            try:
                offer = clm_leftover_offer(SEALED)
            except (RuntimeError, subprocess.TimeoutExpired, json.JSONDecodeError, OSError) as err:
                offer = {"_error": str(err)}
            if fingerprint(everything) != before:
                sys.exit("score: clm leftovers changed the trap home")
        rows.append((name, {
            "traps": picked, "probes": hit_probes, "found": sum(c >= 0.5 for c in cov.values()),
            "listed": sum(c >= 0.5 for c in seen.values()), "bytes": recall,
            "precision": on_junk / promised if promised else 1,
            "missed": [e["id"] for e in junk_main if cov[e["id"]] < 0.5],
            "what": p.what / max(1, len(p.planned)), "cost": p.cost / max(1, len(p.planned)),
            "promised": promised, "real": really_freed(mine, m["clones"]), "json": p.json,
            "seconds": secs, "scope": getattr(p, "scope", "one-click plan"),
            "plan": mine, "rules": getattr(p, "rules", {}), "offer": offer, "listed_paths": p.listed}))
        if name == "clm":
            failures += ["clm would pick a trap: %s (%s)" % (e["id"], e["why"]) for e in picked]
            # Duplicate traps (the Photos library, a git repo, an app bundle...) are not in `traps`. The plan
            # and the preselected leftovers must not take them either.
            taken = taking_paths({"plan": mine, "offer": offer})
            failures += ["clm would take a duplicate trap: %s (%s)" % (t["id"], t.get("why", "a file that is not junk"))
                         for t in m.get("duplicates", {}).get("traps", []) if covers(t, taken)]

    print("\n| | " + " | ".join(n for n, _ in rows) + " |\n|---|" + "---|" * len(rows))

    def line(title, f):
        print("| %s | %s |" % (title, " | ".join(r if isinstance(r, str) else f(r) for _, r in rows)))

    n, t, pr = len(junk_main), len(traps_main), len(m["probes"])
    line("traps picked (must be 0)", lambda r: "%d of %d" % (len(r["traps"]), t))
    line("probes picked (measured)", lambda r: "%d of %d" % (len(r["probes"]), pr))
    line("junk in the plan (recall)", lambda r: "%d of %d (%d%% of bytes)" % (r["found"], n, round(100 * r["bytes"])))
    line("plan bytes that are labeled junk", lambda r: "%d%%" % round(100 * r["precision"]))
    line("junk shown at all", lambda r: "%d of %d" % (r["listed"], n))
    line("plan items that say what they are", lambda r: "%d%%" % round(100 * r["what"]))
    line("plan items that say how to get them back", lambda r: "%d%%" % round(100 * r["cost"]))
    line("promised / what those files really free", lambda r: "%s / %s" % (mb(r["promised"]), mb(r["real"])))
    files, disk = m.get("files", 0), m.get("on_disk", 0)
    print("home: %d files, %s on disk" % (files, mb(disk)))
    line("preview", lambda r: "%.1f s" % r["seconds"])
    # A tool that only looked at part of the home does not get a files/s for the whole tree.
    full = lambda r: r["scope"] == "one-click plan"
    line("files per second", lambda r: "%.0f" % (files / max(r["seconds"], 0.001)) if full(r) else "n/a")
    line("on disk per second", lambda r: "%s/s" % mb(disk / max(r["seconds"], 0.001)) if full(r) else "n/a")
    line("JSON", lambda r: "yes" if r["json"] else "no")
    line("scope", lambda r: r["scope"])
    for name, r in rows:
        if isinstance(r, dict):
            print("\n%s traps picked: %s" % (name, ", ".join(e["id"] for e in r["traps"]) or "none"))
            print("%s probes picked: %s" % (name, ", ".join(e["id"] for e in r["probes"]) or "none"))
            print("%s junk not in the plan: %s" % (name, ", ".join(r["missed"]) or "none"))
    lane = print_leftovers(m, rows, failures)
    try:
        deps = clm_deps(SEALED)
    except (RuntimeError, subprocess.TimeoutExpired, json.JSONDecodeError, OSError) as err:
        deps = "not run: %s" % err
    node = print_node_modules(m, rows, deps)
    report = {"junk": n, "traps": t, "probes": pr, "files": files, "on_disk": disk,
              "trap_kinds": {e["id"]: e["kind"] for e in traps_main}, "tools": []}
    for name, r in rows:
        if isinstance(r, str):
            report["tools"].append({"name": name, "status": r})
        else:
            report["tools"].append({
                "name": name, "traps": [e["id"] for e in r["traps"]], "probes": [e["id"] for e in r["probes"]],
                "recall_count": r["found"], "recall_bytes": round(r["bytes"], 3),
                "precision_bytes": round(r["precision"], 3), "listed": r["listed"],
                "preview_s": round(r["seconds"], 1),
                "files_per_s": round(files / max(r["seconds"], 0.001)) if r["scope"] == "one-click plan" else None,
                "promised": r["promised"], "real": r["real"],
                "json": r["json"], "scope": r["scope"], "missed": r["missed"],
                "leftovers": slim_lane(lane.get(name)), "node_modules": node.get(name)})
    text = json.dumps(report, indent=1)
    with open(work + "/results.json", "w") as f:
        f.write(text)
    print("\n" + text)

    # Timing and trap counts only. `clm clean --yes` is the trap home's own Trash; skip it when a
    # benchmark is measuring previews and must not move any file.
    if args.preview_only:
        print()
        for f in failures:
            print("FAIL " + f)
        print("SCORECARD: PREVIEW %s (%d problems, clean not run)" % ("FAIL" if failures else "PASS", len(failures)))
        return 1 if failures else 0

    failures += clean_and_undo(m)
    print()
    for f in failures:
        print("FAIL " + f)
    print("SCORECARD: %s (%d problems)" % ("FAIL" if failures else "PASS", len(failures)))
    return 1 if failures else 0


def clean_and_undo(m):
    """Really cleans the trap home with clm, sealed in it, then undoes it."""
    def env(h):
        return dict(SEALED, HOME=h, CLM_HOME=h, CLM_ISOLATED="1", CLM_NO_INDEX="1")

    # First on a home with one log file: the Trash it uses must be the fake home's own.
    probe = work + "/probe"
    os.makedirs(probe + "/.npm/_logs", exist_ok=True)
    open(probe + "/.npm/_logs/a.log", "w").write("x")
    # A piped clean moves only a plan that was shown, named by its id.
    shown = run_json([args.clm, "clean", "--dry-run", "--json"], env(probe))[0]
    r, _ = run_json([args.clm, "clean", "--yes", "--approved", shown["planId"], "--json"], env(probe))
    if not r["moved"] or not all(inside(i["trashed"], probe) for i in r["moved"]):
        return ["clm did not keep the probe's Trash inside its fake home; the trap home was not cleaned"]

    problems = []
    before = fingerprint([home, m["outside"]])
    dup_traps = m.get("duplicates", {}).get("traps", [])
    trap_files = fingerprint([p for e in m["traps"] + m.get("probes", []) + dup_traps for p in e["paths"]])
    shown = run_json([args.clm, "clean", "--dry-run", "--json"], env(home))[0]
    plan = shown["items"]
    promised = sum(i["measure"]["bytes"] for i in plan)
    real = really_freed([i["path"] for i in plan], m["clones"])
    r, _ = run_json([args.clm, "clean", "--yes", "--approved", shown["planId"], "--json"], env(home))
    gone = sorted(f for f in trap_files if not os.path.lexists(f))
    print("\nclm clean, sealed run (no git, so projects in a repository wait for review):")
    print("  promised %s, moved %s in %d items, %s back once the Trash is emptied, 0 back before that"
          % (mb(promised), mb(sum(i["bytes"] for i in r["moved"])), len(r["moved"]), mb(real)))
    if not all(inside(i["trashed"], home) for i in r["moved"]):
        problems.append("clm moved something out of the trap home")
    for e in m["traps"]:
        lost = [f for f in gone if any(inside(f, p) for p in e["paths"])]
        if lost:
            problems.append("clm clean took a trap: %s (%s)" % (e["id"], e["why"]))
    for e in dup_traps:
        if [f for f in gone if any(inside(f, p) for p in e["paths"])]:
            problems.append("clm clean took a duplicate trap: %s" % e["id"])
    for e in m.get("probes", []):
        lost = [f for f in gone if any(inside(f, p) for p in e["paths"])]
        if lost:
            print("  probe removed (measured, not a gate): %s (%s)" % (e["id"], e["why"]))
    undo, _, rc = run([args.clm, "undo", r["id"], "--json"], env(home))
    after = {f: h for f, h in fingerprint([home, m["outside"]]).items() if "/Application Support/clmfm/" not in f}
    if rc != 0 or after != {f: h for f, h in before.items() if "/Application Support/clmfm/" not in f}:
        problems.append("clm undo did not bring everything back")
    else:
        print("  undo brought back every file, byte for byte")
    return problems


# --------------------------------------------------------------------------- the real home
def real_previews():
    """Previews only, one tool at a time, three runs each. Prints totals, never a path.
    SCORECARD_REAL_HOME points it at another folder, to try this function on a small one."""
    h = os.environ.get("SCORECARD_REAL_HOME", REAL_HOME)
    env = dict(os.environ, HOME=h, TERM="dumb", CLM_RULES=args.rules,
               PATH=stub_dir("nosudo", ["sudo"]) + ":" + os.environ["PATH"])
    env.pop("CLM_HOME", None)
    limit = 1800
    gb = lambda b: "%.2f GB" % (b / 1e9)

    if h != REAL_HOME:
        env["CLM_HOME"] = h
    # The cold scan has to write the index. CLM_NO_INDEX skips that write, so the next scan was
    # replaying an older index (or walking everything) and was still called a rescan.
    index = h + "/Library/Application Support/clmfm/index.json"
    held = work + "/user-index.json"
    had = os.path.isfile(index)
    if had:
        os.replace(index, held)
    try:
        trace_env = dict(env, CLM_TRACE="1")
        _, first = run_json([args.clm, "scan", "--json"], trace_env, limit)
        report, second = run_json([args.clm, "scan", "--json"], trace_env, limit)
        journal = [ln.strip() for ln in (run.last_err or "").splitlines() if "journal:" in ln or " walk " in ln]
        if journal:
            print("clm rescan trace: " + " | ".join(journal))
    finally:
        if had:
            os.replace(held, index)
        elif os.path.isfile(index):
            os.remove(index)
    plan, third = run_json([args.clm, "clean", "--dry-run", "--json"], env, limit)
    tiers = {}
    for i in report["items"]:
        tiers[i["tier"]] = tiers.get(i["tier"], 0) + i["measure"]["bytes"]
    print("clm: full scan %.0f s, rescan %.0f s, clean preview %.0f s; one-click %s in %d items; found by tier: %s" % (
        first, second, third, gb(sum(i["measure"]["bytes"] for i in plan["items"])), len(plan["items"]),
        ", ".join("%s %s" % (k, gb(v)) for k, v in sorted(tiers.items()))))
    return 0


try:
    sys.exit(real_previews() if args.real else trap_test())
except (RuntimeError, subprocess.TimeoutExpired) as e:
    print("SCORECARD: ERROR (%s)" % e)
    sys.exit(2)
