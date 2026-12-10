#!/usr/bin/env bash
# One-command setup of LINE (Windows desktop app) in a Bottles (Flatpak) bottle.
# Usage: bash install-line.sh [--yes] [bottle-name] [path/to/LineInst.exe]
#   --yes   answer "yes" to every question (still prints the warnings)
# Safe to re-run: slow steps that are already done are skipped.
# It stops the bottle (closing LINE) while changing settings.
# See README.md for what each step does and why. Unofficial; use at your own risk.
set -euo pipefail

YES=0
args=()
for a in "$@"; do
    if [ "$a" = "--yes" ]; then YES=1; else args+=("$a"); fi
done
name="${args[0]:-LINE}"
installer="${args[1]:-}"
runner="soda-11.0-10"
app="com.usebottles.bottles"
root="$HOME/.var/app/$app/data/bottles"
bottle="$root/bottles/$name"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
bcli() { flatpak run --command=bottles-cli "$app" "$@"; }

say()  { printf '\n==> %s\n' "$*"; }
die()  { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
ask()  { # ask "question"  -> returns 0 for yes
    [ "$YES" = 1 ] && { printf '%s [auto-yes]\n' "$1"; return 0; }
    local r=""
    read -r -p "$1 [y/N] " r || true
    [[ "$r" =~ ^[Yy] ]]
}
pause() { read -r -p "$1" _ || die "Needs an interactive terminal for this step."; }
running() { pgrep -x wineserver >/dev/null 2>&1; }
stop_bottle() { bcli stop -b "$name" >/dev/null 2>&1 || true; sleep 3; }
has_dep() { grep -qx -- "- $1" "$bottle/bottle.yml" 2>/dev/null; }
line_exe() { find "$bottle"/drive_c/users/*/AppData/Local/LINE/bin -maxdepth 2 -name "$1" 2>/dev/null | head -1 || true; }

# ---------------------------------------------------------------- 1. tools
say "1/10 Checking tools"
command -v flatpak >/dev/null || die "Flatpak is not installed."
flatpak info "$app" >/dev/null 2>&1 || die "Bottles is not installed. Run: flatpak install flathub $app"
missing=()
for t in openssl osslsigncode; do command -v "$t" >/dev/null || missing+=("$t"); done
if [ "${#missing[@]}" -gt 0 ]; then
    echo "Missing: ${missing[*]}"
    ask "Install them now with sudo apt?" || die "Install them (sudo apt install ${missing[*]}) and re-run."
    sudo apt install -y "${missing[@]}"
fi
[ -d "$root/runners/$runner" ] || die "Runner $runner is not installed. In Bottles: Preferences -> Runners -> install $runner, then re-run."
echo "OK"

# ---------------------------------------------------------------- 2. GPU add-on
say "2/10 GPU add-on"
if [ -r /proc/driver/nvidia/version ]; then
    ver="$(grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)?' /proc/driver/nvidia/version | head -1)"
    have="$(flatpak list --runtime --columns=application 2>/dev/null || true)"
    if grep -qx "org.freedesktop.Platform.GL.nvidia-${ver//./-}" <<<"$have" &&
       grep -qx "org.freedesktop.Platform.GL32.nvidia-${ver//./-}" <<<"$have"; then
        echo "NVIDIA add-ons match driver $ver."
    elif ask "NVIDIA Flatpak add-ons for driver $ver are missing (LINE would exit at start). Run 'flatpak update'?"; then
        flatpak update
    fi
else
    echo "No NVIDIA driver, nothing to do."
fi

# ---------------------------------------------------------------- 3. bottle
say "3/10 Bottle '$name'"
if [ -d "$bottle/drive_c/windows/system32" ]; then
    echo "Already exists, keeping it."
else
    bcli new --bottle-name "$name" --environment application --arch win64 --runner "$runner" 2>&1 | grep -v -E 'INFO|lsteamclient|hid:' || true
    [ -d "$bottle/drive_c/windows/system32" ] || die "Bottle was not created."
fi
bcli edit -b "$name" --win win10 >/dev/null 2>&1 || echo "Could not set Windows 10; set it in the bottle's settings."

# ---------------------------------------------------------------- 4. dependencies
say "4/10 Dependencies (cjkfonts, vcredist2022, d3dcompiler_47)"
deps=(cjkfonts vcredist2022 d3dcompiler_47)
need=(); for d in "${deps[@]}"; do has_dep "$d" || need+=("$d"); done
if [ "${#need[@]}" -eq 0 ]; then
    echo "All installed."
else
    cat <<EOF
Bottles cannot install dependencies from the command line, so please do this once:
  1. Open Bottles -> bottle "$name" -> Dependencies
  2. Install: ${need[*]}   (it can take a few minutes each)
EOF
    while [ "${#need[@]}" -gt 0 ]; do
        pause "Press Enter when done (Ctrl+C to quit)... "
        need=(); for d in "${deps[@]}"; do has_dep "$d" || need+=("$d"); done
        [ "${#need[@]}" -eq 0 ] || echo "Still missing: ${need[*]}"
    done
fi

# ---------------------------------------------------------------- 5. signing
say "5/10 Signing the DLLs"
sig="$(osslsigncode verify -in "$bottle/drive_c/windows/syswow64/gdiplus.dll" 2>&1 || true)"   # exits non-zero: the cert is self-made
if grep -q 'Subject: CN=Microsoft Windows' <<<"$sig"; then
    echo "Already signed."
else
    cat <<'EOF'
This creates a self-made certificate that CLAIMS to be Microsoft and signs every DLL in
this one bottle with it. It defeats LINE's own integrity check inside this bottle. LINE
does not support Linux/Wine and could block this in an update. Do not reuse this bottle
for anything else. A backup of the original DLLs is kept inside the bottle.
EOF
    ask "Continue?" || die "Cannot install LINE without this step."
    stop_bottle
    running && die "A Wine program is still running. Close it (Bottles -> Force Stop) and re-run."
    bash "$here/sign-line-dlls.sh" "$name"
fi

# ---------------------------------------------------------------- 6. LINE
say "6/10 Installing LINE"
if [ -n "$(line_exe LINE.exe)" ]; then
    echo "LINE is already installed."
else
    if [ -z "$installer" ]; then
        installer="$(ls -t "$HOME"/Downloads/LineInst*.exe 2>/dev/null | head -1 || true)"
    fi
    [ -n "$installer" ] && [ -f "$installer" ] || die "LineInst.exe not found. Download the Windows installer from https://line.me/download into ~/Downloads, or pass its path: bash install-line.sh $name /path/LineInst.exe"
    echo "Installer: $installer"
    echo "The installer window will open. Accepting LINE's terms there is your decision."
    cp "$installer" "$bottle/drive_c/LineInst.exe"
    bcli run -b "$name" -e 'C:\LineInst.exe' >/dev/null 2>&1 || true
    pause "Press Enter when the installer has finished (LINE may open or update itself first)... "
    [ -n "$(line_exe LINE.exe)" ] || die "LINE.exe not found. Finish the installation, then re-run."
fi

# ---------------------------------------------------------------- 7. fonts + sound
say "7/10 Fonts, notification sound and graphics"
stop_bottle
for f in "Segoe UI" "Segoe UI Semibold" "Verdana"; do
    bcli reg add -b "$name" -k 'HKEY_CURRENT_USER\Software\Wine\Fonts\Replacements' -v "$f" -d Arial -t REG_SZ >/dev/null 2>&1 ||
        echo "Could not set font replacement for $f"
done
echo "Segoe UI / Segoe UI Semibold / Verdana -> Arial"
# Without this, the first notification after a silence can play as a continuous high tone.
if bcli edit -b "$name" --params pulseaudio_latency:true >/dev/null 2>&1; then
    echo "PulseAudio latency: on"
else
    echo "Could not turn on PulseAudio latency; enable it in the bottle's settings."
fi

# On machines with an NVIDIA card plus integrated graphics, Bottles may pick the integrated
# GPU; LINE's image preview then stays white.
if [ -r /proc/driver/nvidia/version ]; then
    if bcli edit -b "$name" --params discrete_gpu:true >/dev/null 2>&1; then
        echo "Discrete (NVIDIA) GPU: on"
    else
        echo "Could not select the NVIDIA GPU; turn on 'Discrete graphics' in the bottle's settings."
    fi
fi

# ---------------------------------------------------------------- 8. folders
say "8/10 Your Linux folders (optional)"
echo "Shares Desktop, Documents, Downloads, Music, Pictures and Videos with Bottles (NOT your"
echo "whole home) and links the bottle's folders to them. Deleting a file there deletes it on Linux."
if ask "Share and link those six folders?"; then
    flatpak override --user --filesystem=xdg-download --filesystem=xdg-documents --filesystem=xdg-pictures \
        --filesystem=xdg-desktop --filesystem=xdg-music --filesystem=xdg-videos "$app"
    u="$bottle/drive_c/users/steamuser"
    [ -d "$u" ] || u="$bottle/drive_c/users/$USER"
    [ -d "$u" ] || die "Could not find the bottle's user folder."
    # Every link target is shared above: a link Flatpak cannot see crashes LINE's attach button.
    for d in Desktop Documents Downloads Music Pictures Videos; do
        [ -L "$u/$d" ] && continue
        [ -d "$HOME/$d" ] || continue
        if [ -d "$u/$d" ]; then
            if [ -z "$(ls -A "$u/$d")" ]; then rmdir "$u/$d"
            elif [ -e "$u/$d.bottle-original" ]; then echo "Skipping $d: $d.bottle-original already exists"; continue
            else mv "$u/$d" "$u/$d.bottle-original"; fi
        fi
        ln -s "$HOME/$d" "$u/$d"
    done
    echo "Done."
fi

# ---------------------------------------------------------------- 9. overlay fix
say "9/10 Overlay fix and app-menu launcher (optional, recommended)"
echo "LINE's window shadow stays on top of other apps and catches clicks. This builds a tiny"
echo "helper from line-shadow-fix.c that runs inside the bottle and hides it. It also adds a LINE"
echo "app-menu icon that re-opens the running LINE (never a second copy) and has a Quit action."
if ask "Install the overlay fix and launcher?"; then
    cc=x86_64-w64-mingw32-gcc
    if ! command -v "$cc" >/dev/null && ask "The compiler is missing. Install gcc-mingw-w64-x86-64 with sudo apt?"; then
        sudo apt install -y gcc-mingw-w64-x86-64
    fi
    if command -v "$cc" >/dev/null; then
        mkdir -p "$bottle/drive_c/line-shadow-fix"
        stop_bottle
        "$cc" -O2 -s -municode -mwindows "$here/line-shadow-fix.c" -o "$bottle/drive_c/line-shadow-fix/line-shadow-fix.exe" -lshell32
        # RunServices, not Run: Wine skips the Run key on a normal bottle launch.
        if bcli reg add -b "$name" -k 'HKEY_LOCAL_MACHINE\Software\Microsoft\Windows\CurrentVersion\RunServices' \
                -v LineShadowFix -d 'C:\line-shadow-fix\line-shadow-fix.exe' -t REG_SZ >/dev/null 2>&1; then
            echo "Installed. It starts with the bottle."
            fix="$bottle/drive_c/line-shadow-fix"
            cp "$here/line-open.sh" "$fix/line-open.sh"
            # LINE's own icon, taken from the installed program
            icon="com.usebottles.bottles"
            exe="$(line_exe LineLauncher.exe)"
            if [ -n "$exe" ] && command -v python3 >/dev/null; then
                icon="$(python3 -I "$here/extract-icon.py" "$exe" "$fix/line-icon" 2>/dev/null || echo com.usebottles.bottles)"
            fi
            apps="$HOME/.local/share/applications"
            # The file name must start with the Flatpak app ID, or the dock shows the Bottles icon.
            slug="com.usebottles.bottles.LINE"; [ "$name" = "LINE" ] || slug="$slug-${name// /-}"
            mkdir -p "$apps"
            cat > "$apps/$slug.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=LINE
Comment=Open LINE
Exec=/bin/bash "$fix/line-open.sh"
Icon=$icon
Terminal=false
Categories=Network;
StartupWMClass=steam_proton
Actions=Quit;

[Desktop Action Quit]
Name=Quit LINE
Exec=/bin/bash "$fix/line-open.sh" --quit
DESKTOP
            echo "App-menu icon added. Use it instead of any LINE shortcut Bottles created."
        else
            echo "Could not register the helper; see README, step 11."
        fi
    else
        echo "Skipped: no compiler."
    fi
fi

# ---------------------------------------------------------------- 10. verify + start
say "10/10 Checking the result"
bash "$here/verify.sh" "$name" || echo "Some checks failed; see the symptom table in README.md."

opener="$bottle/drive_c/line-shadow-fix/line-open.sh"
launcher="$(line_exe LineLauncher.exe)"
if [ -f "$opener" ]; then
    start_cmd="bash \"$opener\""
    if ask "Start LINE now?"; then bash "$opener" || echo "Could not start LINE."; fi
else
    start_cmd="flatpak run --command=bottles-cli $app run -b $name -e \"$launcher\""
    if [ -n "$launcher" ] && ask "Start LINE now?"; then
        stop_bottle   # a second copy would freeze one that is already running
        nohup flatpak run --command=bottles-cli "$app" run -b "$name" -e "$launcher" >/dev/null 2>&1 &
    fi
fi

cat <<EOF

Finished. To start LINE later, use the LINE icon in your app menu, or:
  $start_cmd
Do not start LINE a second time from Bottles while it is running: that freezes it.
If LINE says "Security verification failed" later, re-run this script (it signs again).
EOF
