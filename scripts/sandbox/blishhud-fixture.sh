# shellcheck shell=bash disable=SC2034,SC2154
# Blish HUD's and Wine Mono's download stand-ins (blishhud, move), read once per run. The stand-in
# wine (lib.sh) plays the installer, Blish HUD's start and taskkill.
[ -z "${BHF:-}" ] || return 0
BHF="$SANDBOX/blishhud" BH="$BOTTLE/drive_c/Blish HUD" MONO="$BOTTLE/drive_c/windows/mono/mono-2.0"
BH_MAC='Software\\\\Wine\\\\AppDefaults\\\\Blish HUD.exe\\\\Mac Driver'
mkdir -p "$BHF/in/Content"
echo "stand-in Blish HUD" >"$BHF/in/Blish HUD.exe" && echo "<configuration/>" >"$BHF/in/Blish HUD.exe.config" && echo XNB >"$BHF/in/Content/ui.xnb"
( cd "$BHF/in" && zip -qr ../Blish.HUD.zip . )
printf '\320\317\021\340\241\261\032\341 stand-in Wine Mono\n' >"$BHF/mono.msi"
export GW2_ON_MAC_BLISHHUD_URL="file://$BHF/Blish.HUD.zip" GW2_ON_MAC_MONO_URL="file://$BHF/mono.msi"
GW2_ON_MAC_BLISHHUD_SIZE="$(stat -f %z "$BHF/Blish.HUD.zip")" GW2_ON_MAC_MONO_SIZE="$(stat -f %z "$BHF/mono.msi")"
GW2_ON_MAC_BLISHHUD_SHA256="$(shasum -a 256 "$BHF/Blish.HUD.zip" | cut -d' ' -f1)"
GW2_ON_MAC_MONO_SHA256="$(shasum -a 256 "$BHF/mono.msi" | cut -d' ' -f1)"
export GW2_ON_MAC_BLISHHUD_SIZE GW2_ON_MAC_MONO_SIZE GW2_ON_MAC_BLISHHUD_SHA256 GW2_ON_MAC_MONO_SHA256
