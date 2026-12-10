#!/usr/bin/env bash
# Read-only checks for a LINE bottle in Bottles (Flatpak). Changes nothing.
# Usage: bash verify.sh [bottle-name]      (default: LINE)
# Output: one PASS / FAIL / WARN / SKIP line per check. Exit code 1 if any FAIL.
set -uo pipefail

name="${1:-LINE}"
root="${BOTTLES_DATA:-$HOME/.var/app/com.usebottles.bottles/data/bottles}"
bottle="$root/bottles/$name"
win="$bottle/drive_c/windows"
fail=0

pass() { printf 'PASS  %s\n' "$*"; }
bad()  { printf 'FAIL  %s\n' "$*"; fail=1; }
warn() { printf 'WARN  %s\n' "$*"; }
skip() { printf 'SKIP  %s\n' "$*"; }

# 1. Bottle exists
if [ -d "$win/system32" ]; then pass "bottle found: $name"; else bad "no bottle at $bottle"; exit 1; fi

# 2. Runner and Windows version
runner="$(sed -n 's/^Runner: *//p' "$bottle/bottle.yml" | head -1)"
[ "$runner" = "soda-11.0-10" ] && pass "runner is $runner" || warn "runner is '$runner' (tested with soda-11.0-10)"
winver="$(sed -n 's/^Windows: *//p' "$bottle/bottle.yml" | head -1)"
[ "$winver" = "win10" ] && pass "Windows version is win10" || warn "Windows version is '$winver' (tested with win10)"

# 3. Dependencies
for dep in cjkfonts vcredist2022 d3dcompiler_47; do
    if grep -qx -- "- $dep" "$bottle/bottle.yml"; then pass "dependency $dep installed"; else bad "dependency $dep missing"; fi
done

# 4. Signing tools
for tool in openssl osslsigncode; do
    command -v "$tool" >/dev/null && pass "$tool installed" || bad "$tool missing (sudo apt install $tool)"
done

# 5. DLLs carry the self-made signature (LINE checks the signer name)
if command -v osslsigncode >/dev/null; then
    for f in syswow64/gdiplus.dll system32/gdiplus.dll; do
        out="$(osslsigncode verify -in "$win/$f" 2>&1 || true)"   # "Failed" is expected: the cert is self-made
        if grep -q 'Subject: CN=Microsoft Windows' <<<"$out"; then
            pass "$f has the Microsoft-named signature"
        else
            bad "$f is not signed as expected (run sign-line-dlls.sh)"
        fi
    done
fi

# 6. Flatpak NVIDIA add-ons match the host driver
if [ -r /proc/driver/nvidia/version ]; then
    ver="$(grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)?' /proc/driver/nvidia/version | head -1)"
    ext="${ver//./-}"
    installed="$(flatpak list --runtime --columns=application 2>/dev/null)"
    for prefix in org.freedesktop.Platform.GL org.freedesktop.Platform.GL32; do
        if grep -qx "$prefix.nvidia-$ext" <<<"$installed"; then pass "$prefix.nvidia-$ext installed"
        else bad "$prefix.nvidia-$ext missing for host driver $ver (run: flatpak update)"; fi
    done
else
    skip "no NVIDIA driver on this host"
fi

# 7. Font replacement (Segoe UI must not map to a serif font)
repl="$(awk '/^\[Software\\\\Wine\\\\Fonts\\\\Replacements\]/{f=1;next} /^\[/{f=0} f' "$bottle/user.reg" 2>/dev/null)"
if grep -q '^"Segoe UI"="Times New Roman"' <<<"$repl"; then
    bad "Segoe UI is replaced by Times New Roman (see README, font step)"
else
    pass "Segoe UI is not replaced by a serif font"
fi

# 8. PulseAudio latency (avoids a high-pitched tone on the first notification)
if grep -qE '^ +pulseaudio_latency: true' "$bottle/bottle.yml"; then
    pass "PulseAudio latency is on"
else
    warn "PulseAudio latency is off (see README, step 10)"
fi

# 9. Shadow overlay fix (optional)
if [ -f "$bottle/drive_c/line-shadow-fix/line-shadow-fix.exe" ] && grep -q '^"LineShadowFix"=' "$bottle/system.reg" 2>/dev/null; then
    pass "shadow overlay fix is installed"
else
    warn "shadow overlay fix is not installed (see README, step 11)"
fi

# 10. Launcher and graphics
if [ -f "$bottle/drive_c/line-shadow-fix/line-open.sh" ]; then
    pass "launcher script is installed"
else
    warn "launcher script is not installed (see README, step 12)"
fi
if [ -r /proc/driver/nvidia/version ]; then
    if grep -qE '^ +discrete_gpu: true' "$bottle/bottle.yml"; then
        pass "bottle uses the discrete GPU"
    else
        warn "discrete GPU is off; image preview may stay white (see README, step 13)"
    fi
fi

# 11. LINE installed
found="$(find "$bottle"/drive_c/users/*/AppData/Local/LINE/bin/current -maxdepth 1 -name LINE.exe 2>/dev/null)"
if [ -n "$found" ]; then
    pass "LINE.exe is installed"
else
    warn "LINE.exe not found yet (install it after signing)"
fi

exit "$fail"
