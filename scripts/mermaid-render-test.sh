#!/usr/bin/env bash
# mermaid-render: the argument guard always runs; the render needs Brave and the pinned npm:mermaid, so it runs only
# where both exist (a desktop machine) and prints a loud SKIPPED line otherwise. The fixtures are the flowchart and
# the parse error that the script was probed with (a real mermaid message, "Parse error on line 2").
set -euo pipefail

src=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
tool=$src/home/dot_local/bin/executable_mermaid-render
fx=$src/scripts/fixtures/mermaid
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
failures=0

fail() {
    echo "not ok  $*" >&2
    failures=$((failures + 1))
}

# expect <exit code> <stderr substring> <name> -- args...
expect() {
    local want=$1 text=$2 name=$3
    shift 4
    local rc=0 err
    err=$("$tool" "$@" 2>&1 >/dev/null) || rc=$?
    if [ "$rc" != "$want" ] || [[ $err != *"$text"* ]]; then
        fail "$name: exit $rc (want $want), stderr: $err"
    else
        echo "ok  $name"
    fi
}

expect 2 "unknown argument: -x" "unknown short flag" -- -x
expect 2 "unknown argument: --input" "long form is refused, not read" -- --input "$fx/flowchart.mmd" -o "$tmp/o.png"
expect 2 "unknown argument: --input=x" "--flag=value is refused" -- --input=x -o "$tmp/o.png"
expect 2 "-i is required" "missing -i" -- -o "$tmp/o.png"
expect 2 "-o is required" "missing -o" -- -i "$fx/flowchart.mmd"
expect 2 "-i needs a value" "-i without its value" -- -i
expect 2 "-o needs a value" "-o without its value" -- -i "$fx/flowchart.mmd" -o
expect 2 "unknown theme: neon" "unknown theme" -- -i "$fx/flowchart.mmd" -o "$tmp/o.png" -t neon
expect 2 "-s needs a positive number" "scale 0" -- -i "$fx/flowchart.mmd" -o "$tmp/o.png" -s 0
expect 2 "no such file" "missing input file" -- -i "$tmp/none.mmd" -o "$tmp/o.png"

skip=""
[ -x /usr/bin/brave-browser ] || [ -x "/Applications/Brave Browser.app/Contents/MacOS/Brave Browser" ] || skip="Brave is not installed"
[ -n "$skip" ] || mise where npm:mermaid >/dev/null 2>&1 || skip="npm:mermaid is not installed (mise)"
if [ -n "$skip" ]; then
    echo "SKIPPED  mermaid-render render tests: $skip. The argument guard above ran; the render did not." >&2
else
    if "$tool" -i "$fx/flowchart.mmd" -o "$tmp/ok.png" -t dark -s 2 2>"$tmp/err"; then
        read -r w h < <(magick identify -format '%w %h\n' "$tmp/ok.png")
        # the diagram is about 190x366 css px; at scale 2 the PNG is cropped to it, not a full browser window
        if [ "${w:-0}" -gt 100 ] && [ "$w" -lt 1000 ] && [ "${h:-0}" -gt 100 ] && [ "$h" -lt 1500 ]; then
            echo "ok  render: ${w}x${h} PNG"
        else
            fail "render: PNG is ${w:-?}x${h:-?}, not close to the diagram"
        fi
        alpha=$(magick "$tmp/ok.png" -format '%[fx:p{0,0}.a]' info:)
        if [ "$alpha" = 0 ]; then
            echo "ok  render: transparent background"
        else
            fail "render: corner alpha is $alpha, want 0"
        fi
    else
        fail "render: flowchart failed: $(<"$tmp/err")"
    fi
    # labels with a non-breaking space and HTML entities: mermaid's SVG holds &nbsp;, which a strict XML re-parse rejected
    if "$tool" -i "$fx/entities.mmd" -o "$tmp/ent.png" 2>"$tmp/err" && [ -s "$tmp/ent.png" ]; then
        echo "ok  render: labels with entities"
    else
        fail "render: entities.mmd failed: $(<"$tmp/err")"
    fi
    expect 1 "Parse error" "syntax error exits 1 with mermaid's message" -- -i "$fx/syntax-error.mmd" -o "$tmp/bad.png"
    [ ! -e "$tmp/bad.png" ] || fail "a failed render left an output file"
fi

[ "$failures" -eq 0 ] || exit 1
