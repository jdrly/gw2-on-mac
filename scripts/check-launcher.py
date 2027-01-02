#!/usr/bin/env python3
"""What src/native and the app's icons must keep, as far as their text shows it (docs/adr/0062). Each
rule is a fault that shipped once and that no compiler reports. Checks' lint job runs it on Linux, and
scripts/verify.sh's lint does. The behaviour behind the rules is checked in the app by
./build.sh --test-model.

  scripts/check-launcher.py
"""
import colorsys
import json
import os
import re
import sys

os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
NATIVE, LAUNCHER = "src/native", "src/native/launcher"
ICONS = ["src/AppIcon.icon"] + ["src/art/DockIcons/%s/AppIcon.icon" % n for n in ("aurene", "charr", "tree")]
SHADOW = 30  # a design's blur is twice SwiftUI's radius
DARKEST = 14.0  # per cent of HSL lightness: a darker rim melts into a dark Dock

# What no source may have, and why
FORBIDDEN = (
    (r"\.terminateLater\b", "holds the main thread, so the quit can hang (answer .terminateCancel and ask)"),
    (r"\.transaction\b|\bwithTransaction\b|\bdisablesAnimations\b", "strips the drawer's and the tabs' slide"),
    (r"(?<![\w.])Link\s*\(", "SwiftUI's link ignores the keyboard focus (use GW2FocusableButton and openURL)"),
    (r"\bmountedTabs\b|\bLazyHStack\b", "a tab made when it is first opened slides in empty"),
    (r"\bshowsBaselineSeparator\b", "deprecated"),
    (r"@(AppStorage|SceneStorage)\b", "reads the app's own preferences (take them from the model)"),
)


def blank(match):
    return re.sub(r"[^\n]", " ", match.group())


def code_of(text):
    """The text without its comments and strings, each character still in its place."""
    return re.sub(r'"""(?:\\.|[^\\])*?"""|"(?:\\.|[^"\\\n])*"|//[^\n]*|/\*.*?\*/', blank, text, flags=re.S)


def group(code, start):
    """What is between the bracket at start and the one that closes it."""
    depth = 0
    for i in range(start, len(code)):
        depth += (code[i] in "({") - (code[i] in ")}")
        if depth == 0:
            return code[start + 1:i]
    return code[start + 1:]


def source_errors(path, text):
    """[(line, what)] for one Swift file."""
    code, name, found = code_of(text), os.path.basename(path), []

    def add(at, what):
        found.append((code.count("\n", 0, at) + 1, what))

    for pattern, why in FORBIDDEN:
        for m in re.finditer(pattern, code):
            add(m.start(), "%s: %s" % (m.group().strip(" ("), why))
    for m in re.finditer(r"\.shadow\s*\(", code):
        radius = re.search(r"\bradius:\s*([\d.]+)", group(code, m.end() - 1))
        if radius and float(radius.group(1)) >= SHADOW:
            add(m.start(), "a shadow with a radius of %s, not below %d" % (radius.group(1), SHADOW))
    for m in re.finditer(r"\.focusable\s*\(", code):
        after = code[m.end() + len(group(code, m.end() - 1)) + 1:]
        if not re.match(r"\s*\.focusEffectDisabled\(\)", after):
            add(m.start(), ".focusable() without .focusEffectDisabled() right after it has the system's blue ring")
    for m in re.finditer(r"\bfunc\s+inter\s*\(", code):
        if "0x6f70737a" not in group(code, code.index("{", m.end())).lower():
            add(m.start(), "Inter without its optical size (opsz, 0x6f70737a)")
    # The launcher gets its preferences from the model: main() alone names the app's own, and the
    # tests only to show that nothing wrote to them
    if name not in ("GW2App.swift", "GW2ModelTests.swift"):
        for m in re.finditer(r"\bUserDefaults\.standard\b|:\s*UserDefaults\??\s*=\s*\.standard\b", code):
            add(m.start(), "%s: take the preferences from the model" % m.group().strip(": "))
    return found


def lightness(stop):
    """A gradient stop's HSL lightness in per cent, or None for a color that isn't one."""
    number = r"([01](?:\.\d+)?|\.\d+)"
    m = re.match(r"(?:srgb|extended-srgb|display-p3):%s,%s,%s(?:,%s)?$" % ((number,) * 4), stop)
    return colorsys.rgb_to_hls(*(float(v) for v in m.groups()[:3]))[1] * 100 if m else None


def icon_errors(icon, assets):
    """What is wrong with an icon.json whose Assets folder has these files."""
    found, groups = [], icon.get("groups") or []
    if icon.get("specular") is not True:
        found.append("no specular: true at its top level")
    if not groups:
        found.append("no groups")
    for i, g in enumerate(groups):
        if g.get("specular") is True:
            found.append("groups[%d] is specular, which draws a second rim on its glow" % i)
        if (g.get("translucency") or {}).get("enabled") is True:
            found.append("groups[%d] is translucent" % i)
    stops = (icon.get("fill") or {}).get("linear-gradient") or []
    if not stops:
        found.append("no fill with a linear-gradient")
    for stop in stops:
        light = lightness(stop)
        if light is None:
            found.append("a gradient stop I can't read: %s" % stop)
        elif light < DARKEST:
            found.append("the gradient stop %s has a lightness of %.1f%%, not %d%%" % (stop, light, DARKEST))
    used = {layer.get("image-name") for g in groups for layer in g.get("layers") or []}
    if used != set(assets):
        found.append("its layers and its Assets differ: %s" % ", ".join(sorted(str(n) for n in used ^ set(assets))))
    return found


def self_check():
    """Each rule finds its fault, and passes the code next to it that is right."""
    swift = (
        ("return .terminateLater", "// not .terminateLater"),
        ("x.transaction { $0.animation = nil }", ".animation(nil, value: shown)"),
        ('Link("Site", destination: url)', 'GW2LinkStyle(focused: false); Text("Link (x)")'),
        ("@State var mountedTabs = Set<String>()", "HStack(spacing: 0) {"),
        ("toolbar.showsBaselineSeparator = false", "/* showsBaselineSeparator\n is gone */"),
        ("@AppStorage(key) var tab", "let preferences: UserDefaults"),
        (".shadow(color: c.opacity(0.5), radius: 36, x: -24)", ".shadow(color: c.opacity(0.5), radius: 18, x: -12)"),
        (".focusable(!blocked).onKeyPress(.space)", ".focusable(a(b))\n  .focusEffectDisabled()"),
        ("func inter(_ size: CGFloat) -> Font { f(0x77676874) }", "func inter(_ size: CGFloat) -> Font { f(0x6F70737A) }"),
        ("init(defaults: UserDefaults = .standard)", "UserDefaults(suiteName: suite)"),
        ("UserDefaults.standard.bool(forKey: key)", '"UserDefaults.standard"'),
    )
    for bad, good in swift:
        assert len(source_errors("X.swift", "a()\n" + bad)) == 1 and source_errors("X.swift", "a()\n" + bad)[0][0] == 2, bad
        assert not source_errors("X.swift", good), good
    fill = {"linear-gradient": ["srgb:0.53,0.13,0.17,1.0", "srgb:0.27,0.07,0.11,1.0"]}
    icon = {"specular": True, "fill": fill, "groups": [{"specular": False, "layers": [{"image-name": "a.svg"}]}]}
    assert not icon_errors(icon, ["a.svg"])
    for change, assets in (
            ({"specular": None}, ["a.svg"]), ({}, ["a.svg", "b.svg"]), ({"fill": {}}, ["a.svg"]),
            ({"fill": {"linear-gradient": ["srgb:0.13,0.05,0.06,1.0"]}}, ["a.svg"]), ({"fill": {"linear-gradient": ["red"]}}, ["a.svg"]),
            ({"groups": [dict(icon["groups"][0], specular=True)]}, ["a.svg"]),
            ({"groups": [dict(icon["groups"][0], translucency={"enabled": True, "value": 0.5})]}, ["a.svg"])):
        assert len(icon_errors(dict(icon, **change), assets)) == 1, change


def main():
    self_check()
    errors, sources = [], []
    for folder, _, files in sorted(os.walk(NATIVE)):
        sources += [os.path.join(folder, f) for f in sorted(files) if f.endswith(".swift")]
    texts = {}
    for path in sources:
        with open(path, encoding="utf-8") as f:
            texts[path] = f.read()
        errors += ["%s:%d: %s" % (path, line, what) for line, what in source_errors(path, texts[path])]
    launcher = "\n".join(code_of(texts[p]) for p in sources if p.startswith(LAUNCHER))
    for what, pattern, count in (("UserDefaults.standard", r"\bUserDefaults\.standard\b", 1), ("func inter(", r"\bfunc inter\(", 1)):
        got = len(re.findall(pattern, launcher))
        if got != count:
            errors.append("%s: %s is there %d times, not %d" % (LAUNCHER, what, got, count))
    for icon in ICONS:
        try:
            with open(icon + "/icon.json", encoding="utf-8") as f:
                errors += ["%s: %s" % (icon, what) for what in icon_errors(json.load(f), os.listdir(icon + "/Assets"))]
        except (OSError, ValueError) as e:
            errors.append("%s: %s" % (icon, e))
    for e in errors:
        print("check-launcher: " + e, file=sys.stderr)
    if errors:
        return 1
    print("ok the launcher's %d sources and %d icons" % (len(sources), len(ICONS)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
