#!/bin/bash
# check-citations.sh fails on a citation of a missing path and passes again once it is fixed: a scratch copy of the
# agent config gets one mutation at a time, and the message has to name the file and the path. Each accepted form is
# tried too: a template, a glob, another repo's path, a pinned and historical citation.
# shellcheck disable=SC2016 # the backticks in the fixtures are literal
set -euo pipefail

src=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/home/dot_config/agents/rules" "$tmp/home/dot_claude/hooks" "$tmp/scripts" "$tmp/ci"
touch "$tmp/scripts/real.sh" "$tmp/home/dot_claude/hooks/executable_real.sh" "$tmp/ci/chezmoi.toml"
printf '{{ .chezmoi.homeDir }}/.config/agents/rules\n' >"$tmp/home/dot_claude/symlink_rules.tmpl"
f=$tmp/home/dot_config/agents/rules/x.md
failures=0

# put <text>: the rule file holds exactly this line
put() { printf '%s\n' "$1" >"$f"; }
expect_fail() {
    local name=$1 pattern=$2 out
    if out=$("$src/scripts/check-citations.sh" "$tmp" 2>&1); then
        echo "not ok  $name: check passed on the mutation" >&2
        failures=$((failures + 1))
    elif ! grep -q -- "$pattern" <<<"$out"; then
        echo "not ok  $name: message lacks '$pattern': $out" >&2
        failures=$((failures + 1))
    else
        echo "ok      $name"
    fi
}
expect_pass() {
    if "$src/scripts/check-citations.sh" "$tmp" >/dev/null 2>&1; then
        echo "ok      $1"
    else
        echo "not ok  $1: check fails" >&2
        failures=$((failures + 1))
    fi
}

put 'See `scripts/real.sh`, and `scripts/`.'
expect_pass "existing file and directory"
put 'See `scripts/gone.sh`.'
expect_fail "missing script" "rules/x.md:1: cites scripts/gone.sh"
put 'The guard in home/dot_claude/hooks/gone.sh.'
expect_fail "missing home path, trailing period" "cites home/dot_claude/hooks/gone.sh,"
put 'See `scripts/gone.sh@abc` (historical).'
expect_fail "pin too short" "cites scripts/gone.sh,"
put 'See `scripts/gone.sh@1a2b3c4d`.'
expect_fail "pinned but not marked historical" "cites scripts/gone.sh,"
put 'See `scripts/gone.sh@1a2b3c4d` (historical).'
expect_pass "pinned and historical"
put 'Run `scripts/<name>.sh`, `scripts/*.sh`, `home/{a,b}`, `scripts/…`.'
expect_pass "templates and globs"
put 'Example: `owner/repo:scripts/gone.sh`, and ../scripts/gone.sh.'
expect_pass "other repo's path"

put 'Hook `~/.claude/hooks/real.sh`, rules `~/.claude/rules` and `~/.claude/rules/x.md`, `~/.config/agents/rules/`.'
expect_pass "managed targets, a symlinked rule"
put 'Copy it to `./scripts/release.sh` in the project.'
expect_pass "a path in the project being worked on"
mkdir -p "$tmp/home/dot_claude/agents"
printf 'It runs `~/.claude/hooks/gone.sh`.\n' >"$tmp/home/dot_claude/agents/x.md"
expect_fail "missing target cited from an agent definition" "agents/x.md:1: cites ~/.claude/hooks/gone.sh,"
rm "$tmp/home/dot_claude/agents/x.md"
put 'The hook `~/.claude/hooks/gone.sh` does it.'
expect_fail "missing hook target" "cites ~/.claude/hooks/gone.sh,"
put 'See `~/.claude/rules/gone.md`.'
expect_fail "missing rule through the symlink" "cites ~/.claude/rules/gone.md,"
put 'See `~/.config/agents/gone.md`.'
expect_fail "missing config target" "cites ~/.config/agents/gone.md,"
put 'The hook `~/.claude/hooks/gone.sh@1a2b3c4d` (historical).'
expect_pass "pinned and historical target"
put 'A template `~/.claude/hooks/<name>.sh` and `~/.claude/projects`.'
expect_fail "unmanaged tool-written dir" "cites ~/.claude/projects,"

# an unreadable file is an error, not "no citations"
put 'Nothing to cite.'
chmod 000 "$f"
if [ "$(id -u)" -ne 0 ]; then
    expect_fail "unreadable file" "grep failed"
fi
chmod 644 "$f"
expect_pass "readable again"

[ "$failures" -eq 0 ]
