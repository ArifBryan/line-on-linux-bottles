#!/usr/bin/env bash
# Open LINE, or bring up the copy that is already running. "--quit" closes it.
# Never starts a second copy: doing that kills Wine's server and freezes the first one.
app="com.usebottles.bottles"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
bottle="$(cd "$here/../.." && pwd)"
name="$(basename "$bottle")"
request="$here/open.request"
# Output is discarded unless a file named "debug" sits next to this script.
log=/dev/null; [ -e "$here/debug" ] && log="$here/line-debug.log"

# Every process that belongs to this bottle (Wine processes, and the sandbox that started them).
bottle_pids() {
    local f p
    for f in /proc/[0-9]*/environ; do
        p="${f#/proc/}"; p="${p%/environ}"
        if tr '\0' '\n' 2>/dev/null < "$f" | grep -qxF "WINEPREFIX=$bottle"; then echo "$p"; fi
    done
    pgrep -f "bottles-cli run .*-b $name( |$)"
}
line_running()    { pgrep -f 'LINE.bin.current.LINE\.exe' >/dev/null; }

quit_line() {
    local pids
    pids="$(bottle_pids)"
    [ -n "$pids" ] && kill $pids 2>/dev/null
    sleep 2
    pids="$(bottle_pids)"
    [ -n "$pids" ] && kill -9 $pids 2>/dev/null
    rm -f "$request"
}

start_line() {
    local exe rel
    exe="$(find "$bottle"/drive_c/users/*/AppData/Local/LINE/bin -maxdepth 1 -name LineLauncher.exe 2>/dev/null | head -1)"
    [ -n "$exe" ] || { echo "LINE is not installed in this bottle" >&2; return 1; }
    rel="${exe#"$bottle"/drive_c/}"
    nohup flatpak run --command=bottles-cli "$app" run -b "$name" -e "C:\\${rel//\//\\}" >"$log" 2>&1 9>&- &
    # Hold the lock until LINE is up, so extra clicks do nothing.
    for _ in $(seq 60); do line_running && break; sleep 0.5; done
    sleep 5
}

# One of these at a time: ignore clicks while a start or quit is in progress.
exec 9>"${XDG_RUNTIME_DIR:-/tmp}/line-open-$name.lock"
flock -n 9 || exit 0

if [ "${1:-}" = "--quit" ]; then
    quit_line
    exit 0
fi

if line_running; then
    # Ask the helper inside the bottle to show LINE. It deletes the file when it has.
    : > "$request"
    for _ in $(seq 10); do [ -e "$request" ] || exit 0; sleep 0.5; done
    # No answer: LINE is frozen. Close it and start fresh.
fi
quit_line
start_line
