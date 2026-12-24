# shellcheck shell=bash disable=SC2034,SC2154
# ReShade's download stand-ins and the helpers its areas share (reshade, addons, presets,
# uninstall), read once per run.
[ -z "${RS_INI_WANT:-}" ] || return 0

# Stand-ins from a local URL: reshade.me's installer (a PE's bytes with a zip appended, as the real
# one is), Microsoft's compiler, and the two effect packs as GitHub zips them (a top folder with
# Shaders, Textures and other files); ReShade64.dll and a ReShade the app didn't place come from
# the shared part (pe/)
RSV="$SANDBOX/reshade.me" PK="$SANDBOX/packs" RSF="$AD/ReShade"
mkdir -p "$RSV/in" "$PK"
make_pe "$RSV/d3dcompiler_47.dll" D3DCompile D3DReflect && printf 'fxc2 (stand-in)\n' >>"$RSV/d3dcompiler_47.dll"
make_pe "$SANDBOX/pe/cef-compiler.dll" D3DCompile D3DCompile2 D3DReflect && printf 'bin64/cef (stand-in)\n' >>"$SANDBOX/pe/cef-compiler.dll"
cp "$SANDBOX/pe/ReShade64.dll" "$RSV/in/" && echo "32-bit" >"$RSV/in/ReShade32.dll"
( cd "$RSV/in" && zip -q ../setup.zip ReShade64.dll ReShade32.dll && zip -q ../no64.zip ReShade32.dll )
{ printf 'MZ stand-in .NET installer\n'; cat "$RSV/setup.zip"; } >"$RSV/ReShade_Setup_6.8.0.exe"
{ printf 'MZ stand-in .NET installer\n'; cat "$RSV/no64.zip"; } >"$RSV/no64.exe"
echo '<html><body>Sign in to the Wi-Fi</body></html>' >"$RSV/portal.exe"
S1="$PK/reshade-shaders-fd00" S2="$PK/SweetFX-93dd"
mkdir -p "$S1/Shaders" "$S1/Textures" "$S2/Shaders/SweetFX" "$S2/Textures/SweetFX"
echo '// ReShade.fxh' >"$S1/Shaders/ReShade.fxh"; echo '// Deband' >"$S1/Shaders/Deband.fx"; echo 'notes' >"$S1/Shaders/notes.txt"
echo 'readme' >"$S1/README.md"; echo 'PNG' >"$S1/Textures/FontAtlas.png"
echo '// CAS' >"$S2/Shaders/SweetFX/CAS.fx"; echo '// SMAA' >"$S2/Shaders/SweetFX/SMAA.fxh"; echo 'PNG' >"$S2/Textures/SweetFX/AreaTex.png"; echo 'MIT' >"$S2/LICENSE"
( cd "$PK" && zip -qr "$RSV/standard.zip" reshade-shaders-fd00 && zip -qr "$RSV/sweetfx.zip" SweetFX-93dd )
# a pack whose file climbs out of its folder (the name patched in place: the same length), and one
# with a link in it
mkdir -p "$PK/bad/Shaders/aa/aa" && echo '// evil' >"$PK/bad/Shaders/aa/aa/evil.fx" && echo '// ok' >"$PK/bad/Shaders/ok.fx"
( cd "$PK" && zip -qr "$RSV/dotdot.zip" bad ) && perl -0777 -pi -e 's{Shaders/aa/aa/evil}{Shaders/../../evil}g' "$RSV/dotdot.zip"
mkdir -p "$PK/linked/Shaders" && ln -s /etc/hosts "$PK/linked/Shaders/hosts.fx" && echo '// ok' >"$PK/linked/Shaders/ok.fx"
( cd "$PK" && zip -qry "$RSV/link.zip" linked )
sz() { stat -f %z "$1"; }
sum() { shasum -a 256 "$1" | cut -d' ' -f1; }
export GW2_ON_MAC_RESHADE_URL="file://$RSV/ReShade_Setup_6.8.0.exe"
GW2_ON_MAC_RESHADE_SIZE=$(sz "$RSV/ReShade_Setup_6.8.0.exe") GW2_ON_MAC_RESHADE_SHA256=$(sum "$RSV/ReShade_Setup_6.8.0.exe")
GW2_ON_MAC_RESHADE_DLL_SHA256=$(sum "$SANDBOX/pe/ReShade64.dll")
export GW2_ON_MAC_RESHADE_SIZE GW2_ON_MAC_RESHADE_SHA256 GW2_ON_MAC_RESHADE_DLL_SHA256
export GW2_ON_MAC_COMPILER_URL="file://$RSV/d3dcompiler_47.dll"
GW2_ON_MAC_COMPILER_SIZE=$(sz "$RSV/d3dcompiler_47.dll") GW2_ON_MAC_COMPILER_SHA256=$(sum "$RSV/d3dcompiler_47.dll")
export GW2_ON_MAC_COMPILER_SIZE GW2_ON_MAC_COMPILER_SHA256
export GW2_ON_MAC_RESHADE_SHADERS_URL="file://$RSV/standard.zip" GW2_ON_MAC_SWEETFX_URL="file://$RSV/sweetfx.zip"
WIN_RSF="Z:$(printf %s "$RSF" | tr / '\\')"
RS_INI_WANT=$(printf '%s\n' '[GENERAL]' 'EffectSearchPaths=.\Shaders\**' 'TextureSearchPaths=.\Textures\**' \
  'PresetPath=.\Presets\ReShadePreset.ini' "IntermediateCachePath=Z:$(printf %s "$CACHE/reshade" | tr / '\\')" '' \
  '[INPUT]' 'KeyOverlay=36,0,0,0' '' '[SCREENSHOT]' 'SavePath=.\Screenshots')
rsst() { g status | sed -n "s/^reshade_state=//p"; }
gdsnap() { (cd "$GD" && find . -maxdepth 1 -type f -exec shasum {} + | sort); }
our_ini() { [ "$(cat "$GD/ReShade.ini" 2>/dev/null)" = "$(printf '[INSTALL]\nBasePath=%s' "$WIN_RSF")" ]; }
# refused <words> [<VAR=value>...]: set reshade on with those is refused, says so, and the game
# folder is as it was, with no ReShade folder
refused() {
  local want=$1; shift
  env "$@" "$G" set reshade on >"$SANDBOX/rs.txt" 2>&1 && return 1
  grep -q "^@error .*$want" "$SANDBOX/rs.txt" && [ "$(gdsnap)" = "$before" ] && [ ! -e "$RSF" ]
}
