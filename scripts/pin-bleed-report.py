#!/usr/bin/env python3
"""The pin-bump bleed report: what a new pin of one of my forks brings into the app, for the pull request
that changes prebuilt.lock (docs/adr/0060).

  scripts/pin-bleed-report.py --repo <dir> <old sha> <new sha>   a Markdown table of old..new
  scripts/pin-bleed-report.py --self-test                        the unit tests (lint)

<dir> is a local clone of the fork, and one run is one fork. It only reads: no fetch, and no network.

A commit is flagged as always on, one that acts without a switch, when it
  - adds or changes a row of an UPSTREAM.md whose switch is none, or that is under a heading "without
    a switch",
  - adds an option to a Config.json.in with a default other than off, changes a default or removes an
    option,
  - or changes a file that may ship (all but NOT_SHIPPED) and reads no switch in the lines it adds.
Every other commit that changes such a file names the switches it reads. That doesn't prove the whole
commit is behind them, and a flag may be wrong too: a change behind a switch an older commit added is
flagged, for one. I read both before I pin.
"""
import json
import os
import re
import subprocess
import sys
import tempfile

# What never ends up in the app: folders with one of these names, dot folders and Markdown. Any other
# file counts, build files too, so a folder nobody thought of is flagged
NOT_SHIPPED = {"docs", "documentation", "test", "tests", "unittests"}
# How many folders name a subsystem (dlls/ntdll, FEXCore/Source/Interface/Core)
DEPTH = {"FEXCore": 4, "Source": 3, "docs": 1, "tests": 1}
# A switch being read: my forks' environment variables, Wine's registry options, and FEX's options. A
# Config.<name> that FEX_CONFIG has no option for is a plain field
READS = re.compile(r'getenv\(\s*"((?:WINE|D9MT|FEX|MULLION|MESA|KK)_\w+)"|get_config_key\([^"]*"(\w+)"')
READS_FEX = re.compile(r'\bConfig\.([A-Z]\w+)|\bFEX_CONFIG_OPT\(\s*\w+,\s*(\w+)')
FEX_CONFIG = "FEXCore/Source/Interface/Config/Config.json.in"
OFF = ("", "0", "false", "off", "none")


class Failed(Exception):
    pass


def git(repo, *args):
    # (a partial clone would fetch what it lacks: it stops instead)
    env = dict(os.environ, GIT_NO_LAZY_FETCH="1", GIT_OPTIONAL_LOCKS="0")
    r = subprocess.run(("git", "-C", repo, "-c", "core.quotepath=off") + args, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=env)
    if r.returncode:
        raise Failed("git %s: %s" % (args[0], r.stderr.decode("utf-8", "replace").strip()))
    return r.stdout.decode("utf-8", "replace")


def commit_of(repo, rev):
    try:
        return git(repo, "rev-parse", "--verify", "--quiet", "--end-of-options", rev + "^{commit}").strip()
    except Failed:
        raise Failed("%s has no commit %s: fetch it first" % (repo, rev))


def changed(repo, sha, merge):
    """[(status, path)]. Of a merge, only the files that differ from every parent: its own edits."""
    out = git(repo, "diff-tree", "-r", "-z", "--root", "--no-commit-id", "--no-renames", "--name-status", *(["-c"] if merge else []), sha).split("\0")
    return list(zip(out[0::2], out[1::2]))


def added(repo, sha, paths):
    """The lines a commit adds to the paths."""
    if not paths:
        return []
    patch = git(repo, "show", "--format=", "--no-renames", "--no-color", "--no-ext-diff", "--no-textconv", "-m", "--first-parent", "-U0", sha, "--", *paths)
    return [l[1:] for l in patch.split("\n") if l.startswith("+") and not re.match(r"\+\+\+ (b/|/dev/null|\")", l)]


def ships(path):
    parts = path.split("/")
    return not (NOT_SHIPPED & {p.lower() for p in parts[:-1]} or parts[0].startswith(".") or path.endswith(".md"))


def subsystem(path):
    parts = path.split("/")
    return "/".join(parts[:-1][:DEPTH.get(parts[0], 2)]) or parts[-1]


def cells(row):
    return [c.strip().strip("`") for c in re.split(r"(?<!\\)\|", row.strip().strip("|"))]


def switchless_rows(text, new):
    """The files of the table rows in new that say they have no switch."""
    found, heading, column = [], "", None
    for line in text.split("\n"):
        if line.startswith("#"):
            heading, column = line.lower(), None
        elif not line.startswith("|"):
            column = None
        elif column is None:
            names = [c.lower() for c in cells(line)]
            column = names.index("switch") if "switch" in names else -1
        elif line in new and not re.match(r"\|[\s:|-]+$", line):
            row = cells(line)
            if "without a switch" in heading or 0 <= column < len(row) and row[column].lower() in ("none", "no", "-", ""):
                found.append(row[0].replace("`", ""))
    return found


def options(text):
    """{option: its default} of a Config.json.in."""
    if not text:
        return {}
    try:
        groups = json.loads(text)["Options"].values()
        return {name: str(o.get("Default", "")) for g in groups for name, o in g.items()}
    except (ValueError, KeyError, AttributeError, TypeError):
        return None


def is_off(default):
    return default.split("::")[-1].lower() in OFF


def plain(name):
    return name.replace("_", "").lower()


def reads(repo, sha, paths):
    """The switches read in the lines a commit adds to the paths."""
    code = [l for l in added(repo, sha, paths) if not re.match(r"\s*(//|/\*|\* )", l)]
    found = {n for l in code for m in READS.findall(l) for n in m if n}
    fex = {n for l in code for m in READS_FEX.findall(l) for n in m if n}
    if fex:
        try:
            known = {plain(o) for o in options(git(repo, "show", sha + ":" + FEX_CONFIG)) or ()}
        except Failed:
            known = set()
        found |= {n for n in fex if plain(n) in known}
    return sorted(found)


def look(repo, sha, parents):
    """(subsystems, why it is always on, the switches it reads, the options it adds) of a commit."""
    merge = len(parents) > 1
    files = changed(repo, sha, merge)
    why, new_options = [], []

    def at(rev, path, there):
        return git(repo, "show", "%s:%s" % (rev, path)) if there else ""

    gone = lambda status: status[-1] == "D"
    for status, path in files:
        name = path.split("/")[-1]
        if name == "UPSTREAM.md" and not gone(status):
            rows = switchless_rows(at(sha, path, True), set(added(repo, sha, [path])))
            why += ["UPSTREAM.md: no switch for " + r for r in dict.fromkeys(rows)]
        elif name == "Config.json.in":
            old = options(at(parents[0] if parents else "", path, status[0] != "A"))
            new = options(at(sha, path, not gone(status)))
            if old is None or new is None:
                why.append("%s can't be read" % path)
                continue
            for o in sorted(set(old) | set(new)):
                if o not in new:
                    why.append("%s is gone (default was %s)" % (o, old[o] or "empty"))
                elif o in old and old[o] != new[o]:
                    why.append("%s's default goes from %s to %s" % (o, old[o] or "empty", new[o] or "empty"))
                elif o not in old and not is_off(new[o]):
                    why.append("%s is new with default %s" % (o, new[o]))
                elif o not in old:
                    new_options.append(o)
    code = [p for _, p in files if ships(p) and not p.endswith("Config.json.in")]
    switches = reads(repo, sha, code)
    if code and not switches and not why:
        why.append(("the merge's own edits" if merge else "code") + " in %s, and no switch read" % ", ".join(sorted({subsystem(p) for p in code})))
    return sorted({subsystem(p) for _, p in files}), why, switches, new_options


def text_cell(s):
    """Plain text in a cell: no table break, and no mention or issue link once GitHub shows it."""
    return "`%s`" % re.sub(r"\s+", " ", s).replace("`", "'").replace("|", "\\|")


def some(items, most=6):
    return ", ".join(text_cell(i) for i in items[:most]) + (", and %d more" % (len(items) - most) if len(items) > most else "")


def report(repo, old, new):
    old, new = commit_of(repo, old), commit_of(repo, new)
    try:
        origin = git(repo, "remote", "get-url", "origin").strip()
    except Failed:
        origin = ""
    m = re.search(r"github\.com[:/]([\w.-]+/[\w.-]+?)(\.git)?/?$", origin)
    slug = m.group(1) if m else ""
    link = lambda s: "[`%s`](https://github.com/%s/commit/%s)" % (s[:10], slug, s) if slug else "`%s`" % s[:10]
    rows, flagged = [], 0
    log = git(repo, "log", "-z", "--reverse", "--topo-order", "--format=%H%x1f%P%x1f%s", "%s..%s" % (old, new))
    for entry in filter(None, log.split("\0")):
        sha, parents, subject = entry.strip("\n").split("\x1f", 2)
        places, why, switches, new_options = look(repo, sha, parents.split())
        flagged += bool(why)
        if why:
            kind = "**Always on**: " + some(why)
        elif switches:
            kind = "Reads " + some(switches)
        elif new_options:
            kind = "Adds %s, off by default" % some(new_options)
        else:
            kind = "No code that ships"
        rows.append("| %s | %s | %s | %s |" % (link(sha), text_cell(subject), some(places) or "none", kind))
    out = ["### Pin-bump bleed report: %s %s..%s" % (slug or text_cell(os.path.basename(os.path.abspath(repo))), link(old), link(new)), ""]
    dropped = git(repo, "rev-list", "--count", "%s..%s" % (new, old)).strip()
    if dropped != "0":
        out += ["**The new pin isn't ahead of the old one: %s commits of the old pin aren't in it by sha** (`git log %s..%s`)." % (dropped, new[:10], old[:10]), ""]
    if not rows:
        return "\n".join(out + ["No new commits."])
    return "\n".join(out + ["%d commits, %d flagged as always on." % (len(rows), flagged), "",
                            "| Commit | Subject | Subsystems | Switches |", "|---|---|---|---|"] + rows)


def self_test():
    failed = []

    def check(what, ok, got=""):
        if not ok:
            failed.append(what)
            print("FAIL %s\n%s" % (what, got))

    with tempfile.TemporaryDirectory() as d:
        for k in [k for k in os.environ if k.startswith("GIT_")]:
            del os.environ[k]
        os.environ.update(GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_NOSYSTEM="1", GIT_AUTHOR_NAME="t", GIT_AUTHOR_EMAIL="t@example.com",
                          GIT_COMMITTER_NAME="t", GIT_COMMITTER_EMAIL="t@example.com")
        git(d, "init", "-q")
        git(d, "remote", "add", "origin", "https://user:secret@github.com/o/fork.git")

        def commit(subject, files, *extra):
            for path, text in files.items():
                os.makedirs(os.path.dirname(os.path.join(d, path)) or d, exist_ok=True)
                with open(os.path.join(d, path), "w", encoding="utf-8") as f:
                    f.write(text)
            git(d, "add", "-A")
            git(d, "commit", "-q", "--allow-empty", "-m", subject, *extra)
            return commit_of(d, "HEAD")

        def config(**defaults):
            return json.dumps({"Options": {"CPU": {k: {"Default": v} for k, v in defaults.items()}}})

        def row(sha, base=None):
            lines = report(d, base or sha + "^", sha).split("\n")
            return next(l for l in lines if l.startswith("| [`" + sha[:10]))

        hooks = "## Hooks\n\n| File | What | Switch | Issue |\n|---|---|---|---|\n"
        fixes = "\n## Fixes without a switch\n\n| File | Fix |\n|---|---|\n"
        up, conf = ".github/gw2/UPSTREAM.md", "FEXCore/Source/Interface/Config/Config.json.in"
        first = commit("Start", {up: hooks + "| `a.c` | x | none | #1 |\n" + fixes, conf: config(Old="true", Gone="false"), "dlls/ntdll/a.c": "int a;\n"})

        def flagged(what, sha, *texts):
            r = row(sha)
            check(what, "**Always on**" in r and all(t in r for t in texts), r)

        def quiet(what, sha, text):
            r = row(sha)
            check(what, "**Always on**" not in r and text in r, r)

        flagged("a dlls/ edit without a switch", commit("Fix a | b `c` @someone #12", {"dlls/ntdll/a.c": "int b;\n"}), "`dlls/ntdll`", "`Fix a \\| b 'c' @someone #12`")
        quiet("a dlls/ edit behind getenv", commit("Gated", {"dlls/ntdll/a.c": 'x = getenv( "WINE_HEAT_X" );\n'}), "Reads `WINE_HEAT_X`")
        quiet("a registry option", commit("Registry", {"dlls/winemac.drv/m.c": 'if (!get_config_key(hkey, appkey, "NativeX", buffer, sizeof(buffer)))\n'}), "Reads `NativeX`")
        flagged("a switch in a comment alone", commit("Comment", {"dlls/ntdll/b.c": '/* getenv("WINE_HEAT_X") */\nint c;\n'}))
        quiet("a test", commit("Test", {"dlls/ntdll/tests/t.c": "int t;\n", "docs/x.md": "x\n", ".github/x.yml": "x\n"}), "No code that ships")
        flagged("a folder nobody listed", commit("Emitter", {"CodeEmitter/CodeEmitter/a.inl": "int e;\n"}), "CodeEmitter/CodeEmitter")
        flagged("a build file", commit("CMake", {"CMakeLists.txt": "x\n"}), "CMakeLists.txt")
        flagged("an environment variable that is no switch", commit("Home", {"dlls/ntdll/h.c": 'getenv("HOME");\n'}))
        r = commit("Row", {up: hooks + "| `a.c` | x | none | #1 |\n| `b.c` | a \\| b | none | #2 |\n| `c.c` | y | `EVPOOL` | none |\n" + fixes,
                           "dlls/ntdll/a.c": 'getenv("WINE_HEAT_Y");\n'})
        flagged("a new UPSTREAM.md row with switch none, next to a gated edit", r, "no switch for b.c")
        check("only the new row without a switch", "a.c`" not in row(r) and "c.c" not in row(r), row(r))
        flagged("a row under Fixes without a switch", commit("Fixes", {up: hooks + fixes + "| `f.c` | z |\n"}), "no switch for f.c")
        flagged("an option on by default", commit("On", {conf: config(Old="true", Gone="false", New="true")}), "New is new with default true")
        quiet("an option off by default", commit("Off", {conf: config(Old="true", Gone="false", New="true", Quiet="false", Enum="A::B::OFF")}), "`Quiet`")
        flagged("a changed default and a removed option", commit("Flip", {conf: config(Old="false", New="true", Quiet="false", Enum="A::B::OFF")}), "Old's default goes from true to false", "Gone is gone")
        quiet("FEX code that reads an option", commit("Opt", {"FEXCore/Source/Interface/Core/C.cpp": "if (CTX->Config.Quiet()) {}\n"}), "Reads `Quiet`")
        flagged("a Config field that is no option", commit("Field", {"Source/Windows/M.cpp": "x = Config.LoopTopAddress;\n"}))
        flagged("an option added next to code that doesn't read it", commit("Both", {
            conf: config(Old="false", New="true", Quiet="false", Enum="A::B::OFF", More="0"), "Source/Windows/M.cpp": "int m;\n"}))
        flagged("a Config.json.in that isn't JSON", commit("Broken", {conf: "{"}), "can't be read")
        flagged("a deleted file", (os.remove(os.path.join(d, "dlls/ntdll/b.c")), commit("Delete", {}))[1])

        main = commit_of(d, "HEAD")
        git(d, "checkout", "-q", "-b", "side", first)
        side = commit("Side", {"dlls/ntdll/s.c": "int s;\n"})
        git(d, "checkout", "-q", "--detach", main)
        git(d, "merge", "-q", "--no-ff", "-m", "Merge side", side)
        merge = commit_of(d, "HEAD")
        quiet("a clean merge", merge, "No code that ships")
        check("the merge's commits are listed", "`Side`" in report(d, main, merge) and "2 commits, 1 flagged" in report(d, main, merge), report(d, main, merge))
        evil = commit("Merge side", {"dlls/ntdll/s.c": "int s2;\n"}, "--amend")
        flagged("a merge with an edit of its own", evil, "the merge's own edits in dlls/ntdll")
        check("a pin that goes back", "1 commits of the old pin aren't in it" in report(d, side, main), report(d, side, main))
        check("nothing new", "No new commits." in report(d, first, first))
        check("no credentials of the remote", "secret" not in report(d, first, main))
        for bad in ("0" * 40, "--all"):
            try:
                report(d, first, bad)
                check("refuses " + bad, False)
            except Failed:
                pass
    print("pin-bleed-report: %s" % ("%d checks failed" % len(failed) if failed else "all checks passed"))
    return 1 if failed else 0


def main(argv):
    if argv == ["--self-test"]:
        return self_test()
    if len(argv) != 4 or argv[0] != "--repo":
        print(__doc__, file=sys.stderr)
        return 2
    try:
        print(report(*argv[1:]))
    except Failed as e:
        print("pin-bleed-report: %s" % e, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
