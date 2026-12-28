#!/bin/bash
# check-labwc-keys.py passes on the real files and fails on each kind of mistake: a scratch copy gets one mutation at a
# time (a keybind without a label, in either version branch too, a stray label, no keybinds at all, a default key
# missing or extra, unparsable or empty documentation). The documentation is a small fixture in the layout of labwc
# 0.20's rc.xml.all, so the test runs where labwc isn't installed.
set -euo pipefail

src=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
tmpl=home/dot_config/labwc/rc.xml.tmpl
tsv=home/dot_config/nvim/labwc-default-keys.tsv
mkdir -p "$tmp/${tmpl%/*}" "$tmp/${tsv%/*}"
failures=0

restore() {
    cp "$src/$tmpl" "$tmp/$tmpl"
    cp "$src/$tsv" "$tmp/$tsv"
}
# doc <key>...: documentation binding the keys, with a commented-out example that must not count
doc() {
    {
        printf '<?xml version="1.0"?>\n<labwc_config>\n<keyboard>\n'
        printf '<keybind key="%s"><action name="Close" /></keybind>\n' "$@"
        printf '<!-- <keybind key="XF86Mail"><action name="Close" /></keybind> -->\n</keyboard>\n</labwc_config>\n'
    } | gzip >"$tmp/doc.gz"
}
keys=()
while IFS=$'\t' read -r key _; do keys+=("$key"); done <"$src/$tsv"

run() { python3 -I "$src/scripts/check-labwc-keys.py" "$tmp" "${1:-$tmp/doc.gz}" 2>&1; }
expect_pass() {
    local out
    if out=$(run "${2:-}"); then echo "ok      $1"; else
        echo "not ok  $1: check fails: $out" >&2
        failures=$((failures + 1))
    fi
}
# expect_fail <name> <pattern> [doc]: the check fails with a message that matches <pattern>
expect_fail() {
    local name=$1 pattern=$2 out
    if out=$(run "${3:-}"); then
        echo "not ok  $name: check passed on the mutation" >&2
        failures=$((failures + 1))
    elif ! grep -q -- "$pattern" <<<"$out"; then
        echo "not ok  $name: message lacks '$pattern': $out" >&2
        failures=$((failures + 1))
    else
        echo "ok      $name"
    fi
}
# edit <file> <awk program>: rewrite a scratch file (awk: BSD sed differs from GNU's)
edit() {
    awk "$2" "$tmp/$1" >"$tmp/edit" && mv "$tmp/edit" "$tmp/$1"
}

restore
doc "${keys[@]}"
expect_pass "baseline"
expect_pass "no documentation installed" "$tmp/absent.gz"

edit "$tmpl" '!/<!-- label: Terminal \(kitty\) -->/'
expect_fail "keybind without a label" "rc.xml.tmpl:[0-9]*: <keybind> without"
restore
# a keybind that only one side of a version branch renders
edit "$tmpl" '!/<!-- label: Snap the window to the left half -->/'
expect_fail "keybind without a label inside a version branch" "rc.xml.tmpl:[0-9]*: <keybind> without"
restore
edit "$tmpl" '{ print } /<\/keyboard>/ { print "<!-- label: nothing -->" }'
expect_fail "label without a keybind" "label without a <keybind>"
restore
edit "$tmpl" '{ sub(/<!-- label: Mute -->/, "<!-- label: Mute -- all -->"); print }'
expect_fail "double hyphen in a label" "a label holds no"
restore
edit "$tmpl" '!/<keybind|<!-- label:/'
expect_fail "no keybinds at all" "no <keybind> found"
restore

doc "${keys[@]}" W-new
expect_fail "default key not listed" "W-new is one of labwc's default keys"
doc "${keys[@]:1}"
expect_fail "listed key labwc doesn't bind" "${keys[0]} is not one of labwc's default keys"
doc "${keys[@]}"
edit "$tsv" '{ print } END { print "W-x no tab" }'
expect_fail "unreadable default key line" "labwc-default-keys.tsv:[0-9]*: expected"
restore
printf 'not gzip' >"$tmp/doc.gz"
expect_fail "documentation that is not gzip" "doc.gz: cannot read"
printf 'not xml' | gzip >"$tmp/doc.gz"
expect_fail "documentation that is not XML" "doc.gz: cannot read"
printf '<labwc_config />' | gzip >"$tmp/doc.gz"
expect_fail "documentation without keybinds" "no <keyboard><keybind> found"
doc "${keys[@]}"
expect_pass "restored"

[ "$failures" -eq 0 ]
