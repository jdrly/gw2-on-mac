#!/usr/bin/env python3
"""Which checks a change can reach: what scripts/verify.sh runs on my machine, and what Checks
(.github/workflows/checks.yml) writes into a pull request's summary (docs/adr/0047). No macOS job starts
from it: I start those by hand, all of them (docs/adr/0060).

  scripts/classify-changes.py --merge-of <sha>   a pull request: HEAD is GitHub's merge of <sha>
  scripts/classify-changes.py --base <ref>       my working tree against its merge base with <ref>
  scripts/classify-changes.py --self-test        the unit tests (Checks' lint job and verify's lint)

--merge-of prints key=value lines: app, renders, addon, packaging and sandbox_jobs (a JSON array, one
object per macOS job). --base prints verify's gates, one a line. Why the sandbox
got what it got goes to stderr.

app: the build and the sandbox; 0 when no changed file can reach build.sh or the sandbox suite.
renders: 0 when every changed file is one the pictures and the Swift model can't depend on. A file
  that isn't on the list runs it. scripts/ui-render.sh reads the app's name from gw2om.sh, so a change
  of that line runs it too.
addon: 1 for addon/, scripts/build-addon.sh, its workflow, scripts/test-unixlib.sh, or the pin
  of the engine, my FEX or my gw2steamclient.
packaging: build.sh, release.sh, stage-components.sh, the launcher kit's pin and scripts, the Steam
  probe, the packaging job's own tests (PACKAGING_TESTS, which reach nothing else), and the workflows.
sandbox: the five groups, unless every changed line is in a place this file knows. A changed line of
  src/gw2om.sh counts for the function it is in (the comment right above a function is its own). The
  function's slices are those OWN gives it and those of every function that calls it, up to the
  commands and lists in HUBS. Two slices at most run, next to core-smoke. Everything else is the
  whole suite: a line outside a function, a function OWN doesn't name (every shared helper: safe_rm,
  run, run_wine's wine_do, the locks, write_rules, apply_engine_files), one with a caller it doesn't
  know, three slices or more, a file it doesn't know, and a diff it can't read.

A slice is never a pass of its group: its job is named sandbox-slice (...), and only a job that runs
a whole group is named sandbox (<group>).
"""
import fnmatch
import json
import os
import re
import subprocess
import sys

os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
BACKEND = "src/gw2om.sh"

# The launcher kit compiled into the app and the pictures: its pin and what fetches it
KIT = "onmac-kit.lock scripts/onmac-kit.sh scripts/shared-cache.sh"
# What only the addon job, on Depot CI, is made of
ADDON_WORKFLOW = ".depot/workflows/addon.yml"
UNIXLIB_TEST = "scripts/test-unixlib.sh"
# What only the packaging-checks job runs
PACKAGING_TESTS = "scripts/test-cache-lock.sh scripts/test-appcast.sh"
# What only lint runs, and what I run by hand on a built app
LINT_ONLY = "scripts/pin-bleed-report.py scripts/check-launcher.py scripts/eval-built-app.sh"

# The groups' jobs with their minutes. (Conservative limits, from slow dev-build runners: runs
# 44464935469 and 44448554814)
GROUPS = {"settings": 19, "sessions": 24, "addons": 24, "rest": 28, "move": 20}
# Each area of scripts/sandbox/ with the seconds a slice of it takes on a runner, about: the Checks
# run 51474914377's, and 20 s for its own install. They only decide which slices share a job.
SLICES = {
    "limit": 25, "install": 45, "settings": 145, "uiscale": 65, "arcdps": 35, "rules": 120, "play": 25,
    "logs": 55, "steam": 105, "watch": 230, "stages": 60, "repair": 110, "loader": 80, "reshade": 115,
    "addons": 145, "presets": 50, "mullion": 60, "prewarm": 90, "uninstall": 50, "arenanet": 90, "import": 70, "move": 180,
    "dev-switches": 250,
}
CORE = "core-smoke"
CORE_COVERS = ("install", "play")
CORE_SECONDS = 50
JOB_SECONDS = 160
SLICE_MINUTES = 12


def words(text):
    return text.split()


# The slices whose checks are about a function, wherever in scripts/sandbox/ they are: a function that
# another area's file checks too has that slice as well. One that isn't here is the whole suite, as is
# every one with checks in three areas (set_arcdps, cmd_uninstall, cmd_repair, sync_uiscale).
OWN = {}
for _slices, _functions in (
    ("install move", "release_dmg macos_fallback"),
    ("settings steam", "set_nativefs"),
    ("uiscale", "uiscale_state"),
    ("rules", "fex_prof_id fex_fixed"),
    ("rules loader", "app_icon app_identity"),
    ("rules dev-switches", "heat_entries fex_entries heat_prof_on sampler_fex"),
    ("arcdps addons", "arcdps_lines sync_arcdps proxy_enabled proxy_safe"),
    ("reshade", """pe_is64 reshade_game_ini our_game_ini reshade_refusal reshade_dll_cached
        reshade_fetch reshade_compiler"""),
    ("reshade addons", "reshade_lines reshade_place sync_reshade"),
    ("presets", """import_name preset_name preset_effects imported_from rs_refuse lines_count names_list
        counted reshade_import reshade_use cmd_reshade"""),
    ("dev-switches", """dev_sets dev_file_version dev_update dev_names dev_gone dev_hostfeatures
        dev_lines dev_entries dev_session_line hf_local_out"""),
    ("loader uninstall", "identity_remove"),
    ("loader", """metal_cache metal_moved metal_follow loader_file loader_unsettled ls_register
        loader_register identity_plist identity_make identity_whole identity_stage
        loader_switch loader_mend loader_settled loader_takes_files engine_files_in"""),
    ("steam", "cmd_end_leftovers cmd_vmmap"),
    ("install play", "steam_open steam_ready cmd_steam_status"),
    ("play", "steam_hold"),
    ("play watch", """steamclient_put steamclient_engine steamclient_dll steamclient_set
        steamclient_restore steamclient_settle"""),
    ("watch", """join_session session_ending start_watcher watch_stage apply_requests watch_exit
        watch_poll watch_end cmd_watch_session"""),
    ("stages", "etime_seconds cmd_session_status"),
    ("stages watch", "session_request session_live"),
    ("repair", "mmdevapi_restore dwrite_label dwrite_switch uiscale_lost"),
    ("repair steam", "libs_other"),
    ("repair watch", "cmd_reinstall_engine"),
    ("prewarm", """prewarm_recipes prewarm_recipes_line prewarm_seed prewarm_key_into prewarm_server_end prewarm_end
        prewarm_recover prepare_shaders prewarm_run cmd_skip_prewarm"""),
    ("uninstall", "cmd_stop_waiting"),
    ("arenanet uninstall", "der_at der_child der_hex sig_read issued_by_ca cmd_check_setup setup_checked setup_place"),
    ("arenanet", "setup_fetch image_client image_bytes image_pass install_image"),
    ("uninstall move", "uninstall_files"),
    ("import", """wine_places source_label game_route_of settings_source game_at game_line
        cmd_scan cmd_check_game import_game import_settings install_imported"""),
    ("move", """addon_dir addon_real addons_save addons_links move_game_real addons_restore
        move_check move_ok move_journal move_rename move_where move_committed
        backend_alive move_session move_session_end move_target move_check_old
        move_inside move_links move_paths move_reshade install_moved rollback_game on_move_exit
        cmd_rollback cmd_move_in move_settings move_changes cmd_start_fresh"""),
):
    for _f in words(_functions):
        OWN[_f] = frozenset(words(_slices))

# The commands and lists that call an area's function as one of their steps: a call from one doesn't
# widen the function it calls, whose own slices check what it does. A change in one of them is the
# whole suite, unless OWN names it too.
HUBS = frozenset(words("""
    rules_text status_build status_graphics status_parts status_game status_switches status_addons steam_ask settings
    setting_state_into launch cmd_play cmd_set cmd_install finish_touches install_bottle
    apply_engine_files apply_registry on_install_exit move_recover recover_pending lock wine_do
    wine_cpu_env loader_settle identity_orphan macos_gate move_undo install_moved import_game
    repair_files uninstall_files dev_lines set_arcdps set_reshade
    sync_uiscale cmd_uninstall
"""))

# A change to one of these runs the check of Mach9's and my loader's real signatures, as a whole
# suite does. (engine_matches and the pins are the whole suite)
SIGNATURE_FUNCTIONS = ("engine_matches", "loader_*", "cmd_check_engine")


class Unknown(Exception):
    """Something that can't be placed: the whole suite."""


def match(path, patterns):
    return any(fnmatch.fnmatchcase(path, p) for p in words(patterns))


# --- src/gw2om.sh: its functions, who calls whom, and what a changed line belongs to

START = re.compile(r"([a-z_][a-z0-9_]*)\(\) \{")


def ends_at(lines, start, limit):
    """The first line that starts with } after start, here-documents aside."""
    until = None
    for j in range(start, limit):
        if until is not None:
            until = None if lines[j].strip("\t") == until else until
            continue
        if j > start and lines[j].startswith("}"):
            return j
        m = re.search(r"(?<!<)<<-?\s*[\"'\\]?([A-Za-z_]+)", lines[j])
        until = m.group(1) if m else None
    return None


def functions(text):
    """{name: (first, last)}, 1-based lines, each with the comment right above it. A function whose
    end isn't plain is left out, so its lines are nobody's."""
    lines = text.split("\n")
    starts = [i for i, l in enumerate(lines) if START.match(l)]
    found, seen = {}, set()
    for k, i in enumerate(starts):
        name = START.match(lines[i]).group(1)
        limit = starts[k + 1] if k + 1 < len(starts) else len(lines)
        if re.search(r"\}(\s+#.*)?$", lines[i]):
            end = i
        else:
            end = ends_at(lines, i, limit)
            if end is None or not re.match(r"\}(\s+#.*)?$", lines[end]):
                found.pop(name, None)
                seen.add(name)
                continue
        first = i
        while first > 0 and lines[first - 1].startswith("#"):
            first -= 1
        if name in seen:
            found.pop(name, None)
            continue
        seen.add(name)
        found[name] = (first + 1, end + 1)
    return found


def code_of(lines):
    return "\n".join(l for l in lines if not re.match(r"\s*#", l))


def callers(text):
    """{function: the functions that name it}; None among them for a line outside every function.
    Any mention outside a comment line counts, so one too many is possible and one too few isn't."""
    lines, place = text.split("\n"), functions(text)
    names = {START.match(l).group(1) for l in lines if START.match(l)}
    inside = set()
    who = {n: set() for n in names}
    for name, (a, b) in place.items():
        inside.update(range(a, b + 1))
        for w in set(re.findall(r"[a-z_][a-z0-9_]*", code_of(lines[a - 1:b]))):
            if w in names and w != name:
                who[w].add(name)
    rest = [l for i, l in enumerate(lines, 1) if i not in inside]
    dispatch = next((i for i, l in enumerate(rest) if l.startswith('case "${1:-}" in')), len(rest))
    # (the dispatch at the end starts the commands: no caller of its own)
    for w in set(re.findall(r"[a-z_][a-z0-9_]*", code_of(rest[:dispatch]))):
        if w in names:
            who[w].add(None)
    return who


def slices_of(name, who, path=()):
    if name in path:
        return set()
    if name not in OWN:
        raise Unknown("%s() isn't one slice's" % name)
    found = set(OWN[name])
    for c in who.get(name, ()):
        if c is None:
            raise Unknown("%s() is used outside every function" % name)
        elif c not in HUBS:
            try:
                found |= slices_of(c, who, path + (name,))
            except Unknown as e:
                raise Unknown("%s() is called by %s(): %s" % (name, c, e))
    return found


def hunks(diff):
    """A -U0 diff's changed lines: [(old lines, new lines)] as sets of 1-based numbers."""
    out = []
    for m in re.finditer(r"^@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@", diff, re.M):
        a, n, b, k = (int(g) if g is not None else 1 for g in m.groups())
        out.append((set(range(a, a + n)), set(range(b, b + k))))
    return out


def owners(text, changed):
    """The functions the changed lines are in."""
    lines, place = text.split("\n"), functions(text)
    at = {i: n for n, (a, b) in place.items() for i in range(a, b + 1)}
    found = set()
    for i in sorted(changed):
        if i in at:
            found.add(at[i])
            continue
        if not 1 <= i <= len(lines):
            raise Unknown("the diff names line %d, which isn't there" % i)
        # (an empty line between two functions is nobody's)
        up, down = i, i
        while up >= 1 and not lines[up - 1].strip():
            up -= 1
        while down <= len(lines) and not lines[down - 1].strip():
            down += 1
        if up == i or up not in at or down not in at:
            raise Unknown("%s line %d is outside every function" % (BACKEND, i))
    return found


def backend_slices(old, new, diff):
    """(slices, the real signatures' check is needed) of a change of src/gw2om.sh."""
    parts = hunks(diff)
    if old is None or new is None or not parts:
        raise Unknown("no readable diff of " + BACKEND)
    slices, signatures = set(), False
    for text, side in ((old, 0), (new, 1)):
        changed = set().union(*(h[side] for h in parts))
        who = callers(text)
        for name in sorted(owners(text, changed)):
            slices |= slices_of(name, who)
            signatures = signatures or match(name, " ".join(SIGNATURE_FUNCTIONS))
    return slices, signatures


# --- The sandbox's jobs

def group_job(group):
    return {"name": "sandbox (%s)" % group, "id": group, "args": "--group " + group,
            "minutes": GROUPS[group], "signatures": group == "settings"}


def slice_job(slices, signatures):
    return {"name": "sandbox-slice (%s)" % ", ".join(slices), "id": "slice-" + "-".join(slices), "args": "--slice " + ",".join(slices), "minutes": SLICE_MINUTES, "signatures": signatures}


def slice_jobs(slices, signatures):
    """core-smoke and the slices, on one or two macOS jobs."""
    left = sorted(set(slices) - set(CORE_COVERS), key=lambda s: SLICES[s])
    first = [CORE]
    if len(left) > 1 or left and CORE_SECONDS + SLICES[left[0]] <= JOB_SECONDS:
        first.append(left.pop(0))
    jobs = [first] + ([left] if left else [])
    # (the signatures' check is about a minute: on the job with less to do)
    seconds = [sum(CORE_SECONDS if s == CORE else SLICES[s] for s in j) for j in jobs]
    light = seconds.index(min(seconds))
    return [slice_job(j, signatures and i == light) for i, j in enumerate(jobs)]


# --- The whole change

def classify(files, patch, texts):
    """files: every changed path (a rename's both names). patch(path): its -U0 diff. texts(): the old
    and the new src/gw2om.sh."""
    out = {"app": 0, "renders": 0, "addon": 0, "packaging": 0, "compatdb": 0, "sandbox_jobs": [], "why": ""}
    if not files:
        raise Unknown("no changed file")
    lock = lock_only = False
    more_than_lock = report = signatures = False
    slices, full, core = set(), [], False
    for f in files:
        doc = match(f, "docs/* release-notes/* *.md") and f != "THIRD_PARTY_NOTICES.md"
        if match(f, "addon/* scripts/build-addon.sh %s %s" % (ADDON_WORKFLOW, UNIXLIB_TEST)):
            out["addon"] = 1
        if match(f, """build.sh scripts/release.sh scripts/stage-components.sh .github/workflows/*
                src/helpers/steam-probe/* src/entitlements/steam-probe.plist """ + KIT + " " + PACKAGING_TESTS):
            out["packaging"] = 1
        if match(f, PACKAGING_TESTS + " " + LINT_ONLY) or f in (ADDON_WORKFLOW, UNIXLIB_TEST):
            continue
        if match(f, "scripts/compatdb-check/* src/gw2om.sh .github/workflows/checks.yml"):
            out["compatdb"] = 1
        if f == "prebuilt.lock":
            lock = True
        elif not doc:
            more_than_lock = True
        if f in ("THIRD_PARTY_NOTICES.md", "addon/ui-scale/gw2-ui-scale.ini") or \
                not (doc or match(f, "addon/* scripts/build-addon.sh")):
            out["app"] = 1
        if not doc and not match(f, """src/gw2om.sh src/collect-logs.sh src/helpers/* prebuilt.lock
                scripts/test-sandbox.sh scripts/sandbox/* scripts/pgrun.c scripts/session-report.sh scripts/verify.sh
                scripts/classify-changes.py scripts/check-safe-rm.sh scripts/release.sh scripts/restage-mac.sh
                scripts/stage-components.sh scripts/app-files.sh scripts/check-appcast.swift
                .github/workflows/* .github/actionlint.yaml scripts/compatdb-check/* addon/* scripts/build-addon.sh"""):
            out["renders"] = 1
        # The sandbox
        area = re.match(r"scripts/sandbox/([a-z-]+)\.sh$", f)
        if f in ("THIRD_PARTY_NOTICES.md", "addon/ui-scale/gw2-ui-scale.ini"):
            full.append(f)
        elif doc or f == "prebuilt.lock" or match(f, "addon/* scripts/build-addon.sh"):
            pass
        elif f in ("src/native/launcher/GW2Updater.swift", "src/Info.plist"):
            core = True  # (the app's id, which the install area checks: docs/adr/0018)
        elif match(f, "src/native/* scripts/ui-render.* src/art/* src/Art/* src/fonts/* src/Fonts/* src/AppIcon.icon/* " + KIT):
            pass
        elif f in ("scripts/session-report.sh", "src/collect-logs.sh"):
            report = True
        elif match(f, "src/loader/*"):
            slices.add("loader")
            signatures = True
        elif area and area.group(1) in SLICES:
            slices.add(area.group(1))
        elif f == BACKEND:
            try:
                s, sig = backend_slices(*texts(), patch(f))
                slices |= s
                signatures = signatures or sig
            except Unknown as e:
                full.append(str(e))
        else:
            full.append(f)
    # The pins alone, or with docs: the build checks them, and the addon job my FEX and gw2steamclient. With any other
    # file, everything they reach
    lock_only = lock and not more_than_lock
    if lock and more_than_lock:
        full.append("prebuilt.lock with other files")
        out["addon"] = 1
    elif lock_only and out["addon"] == 0:
        pins = patch("prebuilt.lock")
        if not hunks(pins) or re.search(r"^[-+](fex|gw2steamclient)_", pins, re.M):
            out["addon"] = 1
    if BACKEND in files:
        backend = patch(BACKEND)
        unread = not hunks(backend)
        if unread or re.search(r"^[-+]ENGINE_(URL|SHA256)=", backend, re.M):
            out["addon"] = 1
        if unread or re.search(r"^[-+]APP_NAME=", backend, re.M):
            out["renders"] = 1
    if report and (slices or core):
        full.append("the session report with other files")
    if len(slices) > 2:
        full.append("%d slices (%s)" % (len(slices), ", ".join(sorted(slices))))
    if full:
        out["sandbox_jobs"] = [group_job(g) for g in GROUPS]
        out["why"] = "the whole suite: " + "; ".join(full)
    elif report:
        # (every group that calls them)
        out["sandbox_jobs"] = [group_job(g) for g in GROUPS if g != "move"]
        out["why"] = "the groups that call the session report"
    elif slices or core:
        out["sandbox_jobs"] = slice_jobs(slices, signatures)
        out["why"] = "slices: " + ", ".join([CORE] + sorted(slices))
    else:
        out["why"] = "no sandbox: nothing it checks changed"
    return out


# --- git

def git(*args):
    r = subprocess.run(("git", "-c", "core.quotepath=off") + args, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if r.returncode:
        raise Unknown("git %s failed: %s" % (args[0], r.stderr.decode("utf-8", "replace").strip()))
    return r.stdout.decode("utf-8", "surrogateescape")


def show(ref, path):
    if ref is None:
        with open(path, encoding="utf-8", errors="surrogateescape") as f:
            return f.read()
    return git("show", "%s:%s" % (ref, path))


def look(base, head):
    """classify, for the diff from base to head (None: the working tree, new files too)."""
    ends = (base,) if head is None else (base, head)
    files = git("diff", "--no-renames", "--name-only", "-z", *ends).split("\0")
    if head is None:
        files += git("ls-files", "--others", "--exclude-standard", "-z").split("\0")
    files = sorted({f for f in files if f})
    patch = lambda p: git("diff", "--no-renames", "--no-color", "--no-ext-diff", "-U0", *ends, "--", p)
    return files, classify(files, patch, lambda: (show(base, BACKEND), show(head, BACKEND)))


def merge_of(sha):
    """GitHub's merge commit: its first parent is the base, its second the pull request's head."""
    parents = git("rev-list", "--parents", "-n", "1", "HEAD").split()[1:]
    if len(parents) != 2 or parents[1] != sha:
        raise Unknown("HEAD isn't the merge of %s" % sha)
    return look(parents[0], "HEAD")


# --- The unit tests

def self_test():
    failed = []

    def check(what, ok, got=""):
        if not ok:
            failed.append(what)
            print("FAIL %s%s" % (what, " (%s)" % (got,) if got != "" else ""))

    text = show(None, BACKEND)
    lines, place, who = text.split("\n"), functions(text), callers(text)

    # The parts read the real file: each function by itself, and what is left without them, is bash
    def parses(t):
        return subprocess.run(["/bin/bash", "-n"], input=t.encode("utf-8", "surrogateescape"),
                              stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0
    check("every function alone parses", parses("\n".join("\n".join(lines[a - 1:b]) for a, b in place.values())))
    inside = {i for a, b in place.values() for i in range(a, b + 1)}
    check("the rest parses", parses("\n".join(l for i, l in enumerate(lines, 1) if i not in inside)))
    check("OWN's functions are there", not set(OWN) - set(place), sorted(set(OWN) - set(place)))
    check("HUBS' functions are there", not HUBS - set(place), sorted(HUBS - set(place)))
    # (a function that ends up as the whole suite anyway has no place in OWN)
    wide = {}
    for n in set(OWN) & set(place):
        try:
            found = slices_of(n, who)
            if len(found) > 2:
                wide[n] = sorted(found)
        except Unknown as e:
            wide[n] = str(e)
    check("OWN's functions are one or two slices'", not wide, wide)
    check("OWN's slices are areas", not set().union(*OWN.values()) - set(SLICES))
    areas = subprocess.run(["/bin/bash", "scripts/test-sandbox.sh", "--areas"], stdout=subprocess.PIPE).stdout.decode().split("\n")
    areas = dict(a.split() for a in areas if a)
    check("the areas are test-sandbox.sh's", set(areas) == set(SLICES) and set(areas.values()) == set(GROUPS), sorted(set(areas) ^ set(SLICES)))
    check("each area has its file", all(os.path.isfile("scripts/sandbox/%s.sh" % a) for a in SLICES))

    # A change of one line in the function (or of the line itself), as git would show it
    def edit(at, new="  :"):
        i = at if isinstance(at, int) else place[at][1]
        changed = lines[:i - 1] + [new] + lines[i - 1:]
        return "\n".join(changed), "@@ -%d,0 +%d @@\n+%s\n" % (i - 1, i, new)

    def run(files, at=None, patches=None, new="  :"):
        t, d = edit(at, new) if at is not None else (text, "")
        p = {BACKEND: d}
        p.update(patches or {})
        return classify(files, lambda f: p.get(f, ""), lambda: (text, t))

    def names(r):
        return [j["name"] for j in r["sandbox_jobs"]]

    whole = [group_job(g)["name"] for g in GROUPS]

    def is_full(what, r):
        check("the whole suite: " + what, names(r) == whole and r["sandbox_jobs"][0]["signatures"], names(r))

    def is_slices(what, r, want):
        got = [s for j in r["sandbox_jobs"] for s in j["args"].split(" ")[1].split(",")]
        check("slices for " + what, sorted(got) == sorted([CORE] + words(want)) and len(r["sandbox_jobs"]) <= 2 and
              all(j["args"].startswith("--slice ") for j in r["sandbox_jobs"]), names(r))

    # One narrow change for every area
    for name, want in (
            ("macos_fallback", "move"), ("set_nativefs", "settings steam"), ("uiscale_state", "uiscale"),
            ("fex_prof_id", "rules dev-switches"), ("app_icon", "rules loader"), ("app_identity", "rules loader"),
            ("hf_local_out", "dev-switches"), ("sync_arcdps", "arcdps addons"), ("reshade_compiler", "reshade addons"),
            ("preset_effects", "presets"),
            ("dev_gone", "dev-switches"), ("identity_plist", "loader"), ("cmd_vmmap", "steam"), ("watch_poll", "watch"),
            ("etime_seconds", "stages steam"), ("steamclient_put", "watch"), ("libs_other", "repair steam"), ("cmd_stop_waiting", "uninstall"),
            ("uninstall_files", "uninstall move"), ("game_line", "import"), ("addons_restore", "move")):
        is_slices(name + "()", run([BACKEND], name), want)
    for a in SLICES:
        is_slices("scripts/sandbox/%s.sh" % a, run(["scripts/sandbox/%s.sh" % a]), "" if a in CORE_COVERS else a)
    is_slices("the comment above a function", run([BACKEND], place["preset_effects"][0] + 1, new="# more"), "presets")
    is_slices("docs next to it", run([BACKEND, "docs/adr/0047-x.md", "README.md"], "preset_effects"), "presets")
    is_slices("src/Info.plist", run(["src/Info.plist"]), "")
    is_slices("GW2Updater.swift", run(["src/native/launcher/GW2Updater.swift"]), "")
    is_slices("src/loader", run(["src/loader/Info.plist"]), "loader")
    for what, r in (("src/loader", run(["src/loader/Info.plist"])), ("loader_switch()", run([BACKEND], "loader_switch"))):
        check("one check of the signatures for " + what, sum(j["signatures"] for j in r["sandbox_jobs"]) == 1)
    check("none for the presets", not any(j["signatures"] for j in run([BACKEND], "preset_effects")["sandbox_jobs"]))

    # The shared, the unknown and the unreadable: the whole suite
    for name in words("""safe_rm run put die log sha256 wine_do lock lock_take unlock lock9 open_lock lock_held write_rules rules_text
            apply_engine_files engine_matches install_engine swap_rename rename_dir settle_engine setting_into setting_valid
            write_settings read_settings read_file_into state_into game_state fetch download cmd_play cmd_install cmd_set launch
            status settings session_set preflight macos_ok set_reshade set_arcdps
            check_download cmd_uninstall cmd_repair repair_files cmd_reset_shaders write_mullion_conf driver_install
            sync_uiscale write_uiscale_ini launcher_ini addon_want addon_imports"""):
        is_full(name + "()", run([BACKEND], name))
    first = next(i for i, l in enumerate(lines, 1) if l.startswith("ENGINE_SHA256="))
    is_full("a pin", run([BACKEND], first, new="ENGINE_SHA256=1"))
    check("a pin runs the addon job", run([BACKEND], first, new="ENGINE_SHA256=1")["addon"] == 1)
    is_full("a row of DEV_SWITCHES", run([BACKEND], lines.index('DEV_SWITCHES="') + 2, new="33 wine #1 unplayed X=1 x"))
    is_full("the dispatch", run([BACKEND], len(lines) - 3, new="  x) y ;;"))
    is_full("a comment of no function", run([BACKEND], 5, new="# x"))
    is_full("a new function", run([BACKEND], place["preset_effects"][0], new="brand_new() { :; }"))
    is_full("no patch", run([BACKEND]))
    is_full("a binary or cut patch", run([BACKEND], patches={BACKEND: "Binary files differ\n"}))
    is_full("a line that isn't there", run([BACKEND], patches={BACKEND: "@@ -999999 +999999 @@\n-a\n+b\n"}))
    is_full("three slices", run([BACKEND, "scripts/sandbox/limit.sh", "scripts/sandbox/stages.sh"], "preset_effects"))
    is_full("the pins with code", run([BACKEND, "prebuilt.lock"], "preset_effects"))
    for f in words("""scripts/sandbox/lib.sh scripts/sandbox/reshade-fixture.sh scripts/sandbox/sparsesum.c scripts/sandbox/new.sh
            scripts/test-sandbox.sh scripts/pgrun.c scripts/classify-changes.py scripts/verify.sh .github/workflows/checks.yml
            .github/workflows/devbuild.yml build.sh src/helpers/sessionlock.c src/callsites/x.txt THIRD_PARTY_NOTICES.md
            addon/ui-scale/gw2-ui-scale.ini something-new"""):
        is_full(f, run([f]))
    # A function that gets a caller from elsewhere widens by itself
    t = text.replace("\nmacos_gate() {", "\nother_thing() {\n  preset_effects\n}\nmacos_gate() {", 1)
    try:
        slices_of("preset_effects", callers(t))
        check("an unknown caller", False)
    except Unknown:
        pass
    try:
        classify([], None, None)
        check("no file at all", False)
    except Unknown:
        pass

    # The jobs that aren't the sandbox's, as docs/adr/0013 and 0046 have them
    def jobs(what, r, app, renders, addon, packaging):
        got = (r["app"], r["renders"], r["addon"], r["packaging"])
        check(what, got == (app, renders, addon, packaging), got)
    jobs("docs alone", run(["docs/x.md", "README.md"]), 0, 0, 0, 0)
    check("docs alone: no sandbox", run(["docs/x.md"])["sandbox_jobs"] == [])
    swift = ["src/native/launcher/GW2App.swift", "src/art/a.png", "src/AppIcon.icon/icon.json"]
    jobs("Swift alone", run(swift), 1, 1, 0, 0)
    check("Swift alone: no sandbox", run(swift)["sandbox_jobs"] == [])
    jobs("the addon", run(["addon/ui-scale/ui.c"]), 0, 0, 1, 0)
    jobs("checks.yml", run([".github/workflows/checks.yml"]), 1, 0, 0, 1)
    for f in (ADDON_WORKFLOW, UNIXLIB_TEST):
        jobs(f, run([f]), 0, 0, 1, 0)
        check(f + ": no sandbox", run([f])["sandbox_jobs"] == [])
    jobs("build.sh", run(["build.sh"]), 1, 1, 0, 1)
    for f in words(KIT):
        jobs(f, run([f]), 1, 1, 0, 1)
        check(f + ": no sandbox", run([f])["sandbox_jobs"] == [])
    for f in words(PACKAGING_TESTS):
        jobs(f, run([f]), 0, 0, 0, 1)
        check(f + ": no sandbox", run([f])["sandbox_jobs"] == [])
    jobs("what only lint runs", run(words(LINT_ONLY)), 0, 0, 0, 0)
    check("what only lint runs: no sandbox", run(words(LINT_ONLY))["sandbox_jobs"] == [])
    for f in words("src/helpers/steam-probe/steam_common.h src/entitlements/steam-probe.plist"):
        check(f + ": packaging", run([f])["packaging"] == 1)
    jobs("a sandbox area", run(["scripts/sandbox/rules.sh"]), 1, 0, 0, 0)
    pins = "@@ -3 +3 @@\n-%s=1\n+%s=2\n"
    jobs("the pins with a FEX line", run(["prebuilt.lock", "docs/x.md"], patches={"prebuilt.lock": pins % ("fex_url", "fex_url")}), 1, 0, 1, 0)
    jobs("the pins with a gw2steamclient line", run(["prebuilt.lock"], patches={"prebuilt.lock": pins % ("gw2steamclient_url", "gw2steamclient_url")}), 1, 0, 1, 0)
    jobs("the pins without one", run(["prebuilt.lock"], patches={"prebuilt.lock": pins % ("ntdll_url", "ntdll_url")}), 1, 0, 0, 0)
    check("the pins alone: no sandbox", run(["prebuilt.lock"])["sandbox_jobs"] == [])
    jobs("the pins without a patch", run(["prebuilt.lock"]), 1, 0, 1, 0)
    jobs("APP_NAME", run([BACKEND], first, new="APP_NAME=x"), 1, 1, 0, 0)
    check("the session report: four groups", names(run(["scripts/session-report.sh"])) == [n for n in whole if "move" not in n])

    # "sandbox (<group>)" reads as that group's pass: only a whole group has the name
    every = [slice_job([a], False) for a in list(SLICES) + [CORE]] + slice_jobs(["rules", "watch"], True) + [group_job(g) for g in GROUPS]
    for j in every:
        group = re.match(r"sandbox \((.*)\)$", j["name"])
        check("the name of " + j["args"], bool(group) == j["args"].startswith("--group ") and
              (not group or j["args"] == "--group " + group.group(1)))
        check("the shape of " + j["args"], re.match(r"--(group|slice) [a-z,-]+$", j["args"]) and re.match(r"[a-z-]+$", j["id"]))
    # Checks' own list, which a run I start by hand runs
    m = re.search(r"^\s*ALL_JOBS='(.*)'$", show(None, ".github/workflows/checks.yml"), re.M)
    check("checks.yml's ALL_JOBS is the whole suite", m and json.loads(m.group(1)) == [group_job(g) for g in GROUPS])

    print("classify-changes: %s" % ("%d checks failed" % len(failed) if failed else "all checks passed"))
    return 1 if failed else 0


def main(argv):
    if argv == ["--self-test"]:
        return self_test()
    if len(argv) != 2 or argv[0] not in ("--merge-of", "--base") or not argv[1]:
        print(__doc__, file=sys.stderr)
        return 2
    try:
        if argv[0] == "--merge-of":
            files, r = merge_of(argv[1])
            for k in ("app", "renders", "addon", "packaging"):
                print("%s=%s" % (k, r[k]))
            print("sandbox_jobs=" + json.dumps(r["sandbox_jobs"], separators=(",", ":")))
        else:
            base = git("merge-base", argv[1], "HEAD").strip()
            if not git("diff", "--name-only", base) and not git("ls-files", "--others", "--exclude-standard"):
                print("classify-changes: no changed files relative to " + argv[1], file=sys.stderr)
                return 0
            files, r = look(base, None)
            gates = ["lint"] + ["compatdb"] * r["compatdb"] + ["swift"] * r["app"] + ["renders"] * (r["app"] and r["renders"])
            if r["app"]:
                for j in r["sandbox_jobs"]:
                    kind, what = j["args"].split(" ")
                    gates.append(("sandbox:" if kind == "--group" else "sandbox-slice:") + what)
            print("\n".join(gates + ["addon"] * bool(r["addon"])))
        print("classify-changes: %d files, %s" % (len(files), r["why"]), file=sys.stderr)
    except Unknown as e:
        print("classify-changes: %s" % e, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
