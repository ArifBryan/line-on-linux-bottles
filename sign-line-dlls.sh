#!/usr/bin/env bash
# Self-sign the DLLs inside one Bottles bottle so LINE's signature check finds one.
# Usage: bash sign-line-dlls.sh [bottle-name]   (default: Line)
# Run it with the bottle stopped, before installing LINE.
set -euo pipefail

name="${1:-Line}"
bottle="$HOME/.var/app/com.usebottles.bottles/data/bottles/bottles/$name"
win="$bottle/drive_c/windows"

[ -d "$win/system32" ] || { echo "No bottle at $bottle" >&2; exit 1; }
for tool in openssl osslsigncode; do
    command -v "$tool" >/dev/null || { echo "Missing $tool: sudo apt install $tool" >&2; exit 1; }
done

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
# LINE rejects other signer names (UNTRUSTED_SIGNER). This certificate is self-made, not Microsoft's.
openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
    -subj "/C=US/ST=Washington/L=Redmond/O=Microsoft Corporation/CN=Microsoft Windows" \
    -addext "extendedKeyUsage=codeSigning" \
    -keyout "$tmp/key.pem" -out "$tmp/cert.pem" 2>/dev/null

backup="$bottle/dll-backup-$(date +%Y%m%d-%H%M%S)"
mkdir "$backup"

signed=0 skipped=0
for dir in system32 syswow64; do
    [ -d "$win/$dir" ] || continue
    cp -a "$win/$dir" "$backup/$dir"
    while IFS= read -r -d '' dll; do
        if osslsigncode sign -certs "$tmp/cert.pem" -key "$tmp/key.pem" \
                -in "$dll" -out "$tmp/out.dll" >/dev/null 2>&1; then
            # replaces a symlink with a real file, so the runner itself is not touched
            mv -f "$tmp/out.dll" "$dll"
            signed=$((signed + 1))
        else
            rm -f "$tmp/out.dll"
            skipped=$((skipped + 1))   # includes files that are already signed
        fi
    done < <(find "$win/$dir" -iname '*.dll' -xtype f -print0)
done

# Keeps Bottles from running a forced "wineboot -u", which would restore unsigned DLLs.
echo 9999999999 > "$bottle/.fonts_stamp"

echo "Signed $signed, skipped $skipped. Backup: $backup"
