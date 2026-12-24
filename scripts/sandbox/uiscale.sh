# shellcheck shell=bash disable=SC2034,SC2154
# The larger interface (addon). Slice uiscale, group settings.

section "The larger interface (addon)"
check "uiscale_addon=off by default" [ "$(sett uiscale_addon)" = off ]
check "set uiscale on" g set uiscale on
check "  version.dll in the game folder" same "$COMP/ui-scale/version.dll" "$GD/version.dll"
check "  the ini: scale 1.75, sans cronos, cinema 0 (off on this line)" sh -c "grep -qx 'scale=1.75' '$GD/gw2-ui-scale.ini' && grep -qx 'sans=cronos' '$GD/gw2-ui-scale.ini' && grep -qx 'cinema=0' '$GD/gw2-ui-scale.ini'"
check "  no registry override for it (the game's compatdb rules carry that on this line): Gw2-64.exe's one section is Native fullscreen's" \
  eval '[ "$(grep -c "AppDefaults.*Gw2-64" "$BOTTLE/user.reg")" = 1 ] && reg "$GW2_MAC" NativeFullscreen n'
check "  uiscale_addon=on" [ "$(sett uiscale_addon)" = on ]
check "set uiscale_size 2.0 and sans off: the ini follows" sh -c "'$G' set uiscale_size 2.0 >/dev/null && '$G' set uiscale_sans off >/dev/null && grep -qx 'scale=2.0' '$GD/gw2-ui-scale.ini' && grep -qx 'sans=keep' '$GD/gw2-ui-scale.ini'"
echo "addon log" >"$GD/gw2-ui-scale.log"
check "set uiscale off: dll and ini gone, the log moved to Logs" sh -c "'$G' set uiscale off >/dev/null && [ ! -e '$GD/version.dll' ] && [ ! -e '$GD/gw2-ui-scale.ini' ] && [ ! -e '$GD/gw2-ui-scale.log' ] && ls '$LOGS'/gw2-ui-scale-*.log >/dev/null"
echo "another addon" >"$GD/version.dll"
check "another version.dll: uiscale_addon=foreign" [ "$(sett uiscale_addon)" = foreign ]
g set uiscale on >/dev/null 2>&1 || true
check "  turning it on leaves the other dll alone" has "$GD/version.dll" "another addon"
g set uiscale off >/dev/null 2>&1 || true
check "  turning it off leaves it alone too" has "$GD/version.dll" "another addon"
rm -f "$GD/version.dll"
# The import bodies for every player (#415, docs/adr/0030; #479, docs/adr/0039), with an addon that
# has them alone at enabled=0 and says so: a stand-in in place of the sandbox's pre-#404 stand-in
# (the bundled real addon is kept in UIREAL). With the larger interface off the addon is in the game
# folder all the same, enabled=0 and imports=1 last in its ini, version.dll first in the game's load
# order and GW2_UI_SCALE_IMPORTS=1 (plus GW2_UI_SCALE_BARGE_CS=1 and GW2_UI_SCALE_FAST_QPC=1 when
# named) in its rule, unset for CefHost.exe. A version.dll I delete comes back at Repair. With the
# larger interface on: enabled=1. set imports off: imports=0 and none of the three variables, and
# with the larger interface off no addon. Another program's version.dll stays as it is and doesn't
# go first. (The pre-#404 stand-in back after; the rules to a file, read with sed: no grep -q on a
# pipe under pipefail)
cp "$COMP/ui-scale/version.dll" "$SANDBOX/ui-dll.keep"
printf 'x\0gw2-on-mac ui-scale imports-only\0GW2_UI_SCALE_IMPORTS\0GW2_UI_SCALE_BARGE_CS\0GW2_UI_SCALE_FAST_QPC\0' >"$COMP/ui-scale/version.dll"
ui_ini() { [ "$(grep -E '^(enabled|imports)=' "$GD/gw2-ui-scale.ini" | tr '\n' ' ')" = "enabled=$1 imports=$2 " ] && [ "$(tail -1 "$GD/gw2-ui-scale.ini")" = "imports=$2" ]; }
imp_rule() { # <version first: yes|no> <GW2_UI_SCALE_IMPORTS: yes|no> [<also check BARGE_CS & FAST_QPC: all>]
  local k
  g rules >"$SANDBOX/imp-rules.txt"
  if [ "$1" = yes ]; then sed -n 1p "$SANDBOX/imp-rules.txt" | grep -q ';dll_overrides=version=n,b'; else ! grep -q 'version=n,b' "$SANDBOX/imp-rules.txt"; fi || return 1
  if [ "$2" = yes ]; then
    for k in GW2_UI_SCALE_IMPORTS $([ "${3:-}" = all ] && echo "GW2_UI_SCALE_BARGE_CS GW2_UI_SCALE_FAST_QPC"); do
      sed -n 1p "$SANDBOX/imp-rules.txt" | grep -qE ";env=$k=1(;|\$)" && sed -n 2p "$SANDBOX/imp-rules.txt" | grep -qE ";env=$k=(;|\$)" || return 1
    done
  else
    ! grep -q -e GW2_UI_SCALE_IMPORTS -e GW2_UI_SCALE_BARGE_CS -e GW2_UI_SCALE_FAST_QPC "$SANDBOX/imp-rules.txt"
  fi
}
check "imports on by default, with no row; set imports on with the larger interface off: the addon in the game folder, enabled=0, imports=1; version.dll first and GW2_UI_SCALE_IMPORTS, BARGE_CS and FAST_QPC in the game's rule; uiscale_addon=off" \
  eval '[ "$(sett imports imports_state)" = on/ok ] && g set imports on >/dev/null && same "$COMP/ui-scale/version.dll" "$GD/version.dll" && ui_ini 0 1 && imp_rule yes yes all && [ "$(sett uiscale_addon)" = off ]'
rm -f "$GD/version.dll"
out=$(g repair 2>&1) && rc=0 || rc=$?
check "  a version.dll I deleted: Repair puts it back" eval '[ "$rc" = 0 ] && same "$COMP/ui-scale/version.dll" "$GD/version.dll" && ui_ini 0 1'
check "  set uiscale on: enabled=1, imports=1" eval 'g set uiscale on >/dev/null && same "$COMP/ui-scale/version.dll" "$GD/version.dll" && ui_ini 1 1 && imp_rule yes yes all'
check "  set imports off with the larger interface on: the addon stays, imports=0, no GW2_UI_SCALE_IMPORTS, BARGE_CS or FAST_QPC, the rules file written again for a game started from an open Steam" \
  eval 'g set imports off >/dev/null && [ -f "$GD/version.dll" ] && ui_ini 1 0 && imp_rule yes no && [ "$(cat "$AD/compatdb.rules")" = "$(cat "$SANDBOX/imp-rules.txt")" ]'
check "  and the larger interface off: no addon, neither in the game's rule" \
  eval 'g set uiscale off >/dev/null && [ ! -e "$GD/version.dll" ] && [ ! -e "$GD/gw2-ui-scale.ini" ] && imp_rule no no && same "$AD/compatdb.rules" "$SANDBOX/imp-rules.txt"'
echo 'exe=Gw2-64.exe;dll_overrides=custom=n,b' >"$AD/compatdb.local"
for row in 'uiscale on' 'uiscale_size 2.0' 'uiscale_sans off' 'uiscale_cinema off'; do
  : >"$AD/compatdb.rules"
  check "  set $row refreshes the next start from an open Steam, keeping my local override" \
    eval 'g set "${row% *}" "${row#* }" >/dev/null && imp_rule yes no && same "$AD/compatdb.rules" "$SANDBOX/imp-rules.txt" && [ "$(tail -1 "$AD/compatdb.rules")" = "exe=Gw2-64.exe;dll_overrides=custom=n,b" ]'
done
rm "$AD/compatdb.local"
g set uiscale off >/dev/null
check "  set imports on: the addon back, enabled=0" eval 'g set imports on >/dev/null && [ -f "$GD/version.dll" ] && ui_ini 0 1 && imp_rule yes yes'
rm -f "$GD/version.dll" "$GD/gw2-ui-scale.ini"
mv -f "$GD/gw2-ui-scale.log" "$SANDBOX/" 2>/dev/null || true
echo "another addon" >"$GD/version.dll"
check "  another version.dll: left alone, not first in the game's load order, no GW2_UI_SCALE_IMPORTS" \
  eval 'g set imports on >/dev/null && has "$GD/version.dll" "another addon" && [ ! -e "$GD/gw2-ui-scale.ini" ] && imp_rule no no'
rm -f "$GD/version.dll"
# The launcher's size (#446, docs/adr/0035): the ini's launcher= is the row's value while Retina is
# on and 0 otherwise, right before imports=, and with the larger interface and imports off the addon
# goes in for it alone (enabled=0), when it says so (UI_LAUNCHER_MARK)
printf 'x\0gw2-on-mac ui-scale imports-only\0gw2-on-mac ui-scale launcher-size\0GW2_UI_SCALE_IMPORTS\0' >"$COMP/ui-scale/version.dll"
ui_launcher() { # <launcher=> <enabled=> <imports=>
  [ -f "$GD/version.dll" ] && [ "$(grep -E '^;*launcher=' "$GD/gw2-ui-scale.ini" | tr '\n' ' ')" = "launcher=$1 " ] &&
    [ "$(tail -2 "$GD/gw2-ui-scale.ini" | head -1)" = "launcher=$1" ] && ui_ini "$2" "$3"
}
check "Launcher size: off by default, ok with Retina on and an addon that says so; set refuses a value it doesn't offer" \
  eval '[ "$(sett launcher launcher_state)" = off/ok ] && ! "$G" set launcher 1.8 >/dev/null 2>&1 && ! "$G" set launcher on >/dev/null 2>&1'
check "  off: the ini says launcher=0, before imports=1" eval 'g set imports on >/dev/null && ui_launcher 0 0 1'
for v in 1.5 1.75 2; do
  check "  set launcher $v: launcher=$v in the ini, the addon first in the game's rule" eval 'g set launcher '"$v"' >/dev/null && ui_launcher '"$v"' 0 1 && imp_rule yes yes'
done
check "  set imports off: the addon stays for the launcher alone, enabled=0, imports=0, version.dll first, no GW2_UI_SCALE_IMPORTS; uiscale_addon=off" \
  eval 'g set imports off >/dev/null && ui_launcher 2 0 0 && imp_rule yes no && [ "$(sett uiscale_addon)" = off ]'
g set launcher off >/dev/null
check "  set launcher off, then 2 with imports off: the rules file written again, version.dll first, for a game started from an open Steam" \
  eval '! grep -q version=n,b "$AD/compatdb.rules" && g set launcher 2 >/dev/null && imp_rule yes no && [ "$(cat "$AD/compatdb.rules")" = "$(cat "$SANDBOX/imp-rules.txt")" ]'
check "  set retina off: the row greyed, saying why, set launcher refused, launcher=2 kept in settings.conf; the addon out, and out of the rules file" \
  eval 'g set retina off >/dev/null && [ "$(sett launcher_state)" = "off:Needs Retina, which is off." ] && ! "$G" set launcher 1.5 >/dev/null 2>&1 && grep -qx launcher=2 "$AD/settings.conf" && [ ! -e "$GD/version.dll" ] && [ ! -e "$GD/gw2-ui-scale.ini" ] && imp_rule no no && [ "$(cat "$AD/compatdb.rules")" = "$(cat "$SANDBOX/imp-rules.txt")" ]'
check "  and imports on: the addon back with launcher=0" eval 'g set imports on >/dev/null && ui_launcher 0 0 1'
check "  set retina on: launcher=2 again" eval 'g set retina on >/dev/null && ui_launcher 2 0 1'
check "  with the larger interface on: enabled=1, launcher=2" eval 'g set uiscale on >/dev/null && ui_launcher 2 1 1'
g set uiscale off >/dev/null; g set imports off >/dev/null
check "  set launcher off with the larger interface and imports off: no addon" eval 'g set launcher off >/dev/null && [ ! -e "$GD/version.dll" ] && imp_rule no no'
g set launcher 2 >/dev/null
printf 'x\0gw2-on-mac ui-scale imports-only\0GW2_UI_SCALE_IMPORTS\0' >"$COMP/ui-scale/version.dll"
check "  an addon from before the launcher's size: the row greyed, saying so, set launcher refused; with imports off a launcher=2 left in settings.conf brings no addon" \
  eval '[ "$(sett launcher_state)" = "off:This build'"'"'s interface addon can'"'"'t set the launcher'"'"'s size." ] && ! "$G" set launcher 1.5 >/dev/null 2>&1 && g repair >/dev/null 2>&1 && grep -qx launcher=2 "$AD/settings.conf" && [ ! -e "$GD/version.dll" ] && imp_rule no no'
printf 'x\0gw2-on-mac ui-scale imports-only\0gw2-on-mac ui-scale launcher-size\0GW2_UI_SCALE_IMPORTS\0' >"$COMP/ui-scale/version.dll"
g set launcher off >/dev/null; g set imports on >/dev/null
rm -f "$GD/version.dll" "$GD/gw2-ui-scale.ini"
mv -f "$GD/gw2-ui-scale.log" "$SANDBOX/" 2>/dev/null || true
cp "$SANDBOX/ui-dll.keep" "$COMP/ui-scale/version.dll"
check "  a pre-#404 addon, from before the bodies alone: none with the larger interface off" \
  eval 'g set imports on >/dev/null && [ ! -e "$GD/version.dll" ] && imp_rule no no'
check "  the bundled real addon (UIREAL) names imports-only, launcher-size and all three import switches" \
  eval 'LC_ALL=C grep -aqF "gw2-on-mac ui-scale imports-only" "$UIREAL" && LC_ALL=C grep -aqF "gw2-on-mac ui-scale launcher-size" "$UIREAL" && LC_ALL=C grep -aqF GW2_UI_SCALE_IMPORTS "$UIREAL" && LC_ALL=C grep -aqF GW2_UI_SCALE_BARGE_CS "$UIREAL" && LC_ALL=C grep -aqF GW2_UI_SCALE_FAST_QPC "$UIREAL"'

