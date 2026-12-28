#!/bin/bash
# keys, on a scratch data dir with fake openers and notify-send on a PATH of its own (no login PATH, no fish): the page
# and the Neovim page are opened, a missing page is reported on stderr and as a notification with a non-zero exit, and
# so is an opener that fails. A held key opens the page once.
set -euo pipefail

src=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/data/nvim" "$tmp/run"
# shellcheck disable=SC2016 # expanded by the fakes
for name in xdg-open open notify-send; do
    printf '#!/bin/sh\necho "%s $*" >>"$LOG"\n[ "%s" = notify-send ] || exit "${OPENER_EXIT:-0}"\n' "$name" "$name" >"$tmp/bin/$name"
    chmod +x "$tmp/bin/$name"
done
failures=0
opener=xdg-open
[ "$(uname)" != Darwin ] || opener=open

# expect <name> <status> <log line or ""> <stderr pattern or ""> [args...]
expect() {
    local name=$1 status=$2 logged=$3 pattern=$4 rc=0
    shift 4
    : >"$tmp/log"
    [ -n "${REPEAT:-}" ] || rm -f "$tmp/run/keys.last"
    env -i PATH="$tmp/bin:/usr/bin:/bin" HOME="$tmp" XDG_DATA_HOME="$tmp/data" XDG_RUNTIME_DIR="$tmp/run" LOG="$tmp/log" \
        OPENER_EXIT="${OPENER_EXIT:-0}" "$src/home/dot_local/bin/executable_keys" "$@" 2>"$tmp/err" || rc=$?
    if [ "$rc" -eq "$status" ] && { [ -z "$logged" ] || grep -q -- "$logged" "$tmp/log"; } \
        && { [ -z "$pattern" ] || grep -q -- "$pattern" "$tmp/err"; }; then
        echo "ok      $name"
    else
        echo "not ok  $name: exit $rc, log: $(cat "$tmp/log"), stderr: $(cat "$tmp/err")" >&2
        failures=$((failures + 1))
    fi
}

expect "missing page: stderr and non-zero" 1 "notify-send .*run :Cheatsheet" "no page yet"
: >"$tmp/data/nvim/cheatsheet.html"
expect "opens the page" 0 "^$opener $tmp/data/nvim/cheatsheet.html\$" ""
expect "missing Neovim page" 1 "notify-send" "cheatsheet-neovim.html" neovim
: >"$tmp/data/nvim/cheatsheet-neovim.html"
expect "opens the Neovim page" 0 "^$opener $tmp/data/nvim/cheatsheet-neovim.html\$" "" neovim
OPENER_EXIT=3 expect "a failing opener is reported" 3 "notify-send .*could not open" "exit 3"
expect "unknown argument" 2 "" "usage" tmux
if [ "$(uname)" = Linux ]; then # labwc repeats a held key; elsewhere there is no guard
    expect "first press opens" 0 "^$opener " ""
    REPEAT=1 expect "a repeat exits quietly" 0 "" ""
    if [ -s "$tmp/log" ]; then
        echo "not ok  a repeat opened the page again: $(cat "$tmp/log")" >&2
        failures=$((failures + 1))
    fi
    echo $(($(date +%s%3N) - 900)) >"$tmp/run/keys.last"
    REPEAT=1 expect "a press after the window opens" 0 "^$opener " ""
fi

[ "$failures" -eq 0 ]
