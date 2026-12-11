#!/bin/bash
# check-rules-index.sh fails on each kind of disagreement and passes again once it is reverted: a scratch copy of
# the rules and their index gets one mutation at a time (a rule file missing from the index, a section with no rule
# file, a pattern in only the rule, a pattern in only the index, an unreadable index line, an unreadable paths item,
# an empty paths list, a missing index), and the message has to name the file.
# shellcheck disable=SC2016 # the backticks are literal Markdown
set -euo pipefail

src=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
agents=$tmp/home/dot_config/agents
mkdir -p "$agents"
cp -R "$src/home/dot_config/agents/RULES.md" "$src/home/dot_config/agents/rules" "$agents/"
failures=0

# expect_fail <name> <pattern>: the check fails with a message that matches <pattern>
expect_fail() {
    local name=$1 pattern=$2 out
    if out=$("$src/scripts/check-rules-index.sh" "$tmp" 2>&1); then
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
    if "$src/scripts/check-rules-index.sh" "$tmp" >/dev/null 2>&1; then
        echo "ok      $1"
    else
        echo "not ok  $1: check fails on the unmutated copy" >&2
        failures=$((failures + 1))
    fi
}
# restore: put the scratch copy back to the real files
restore() {
    cp "$src/home/dot_config/agents/RULES.md" "$agents/RULES.md"
    rm -rf "$agents/rules"
    cp -R "$src/home/dot_config/agents/rules" "$agents/rules"
}

expect_pass "baseline"

printf -- '---\npaths:\n  - "**/*.x"\n---\nbody\n' >"$agents/rules/new.md"
expect_fail "rule file missing from the index" "no section for rules/new.md"
restore
expect_pass "reverted"

printf '\n## rules/ghost.md: nothing\n\n- `**/*.x`\n' >>"$agents/RULES.md"
expect_fail "index section with no rule file" "RULES.md:[0-9]*: section for rules/ghost.md, which does not exist"
restore

# awk, not sed: a newline in a sed replacement is GNU-only, and the gate also runs on macOS
awk '{ print } $0 == "  - \"**/*.mk\"" { print "  - \"**/*.extra\"" }' "$src/home/dot_config/agents/rules/shell.md" \
    >"$agents/rules/shell.md"
expect_fail "pattern only in the rule" "shell.md:[0-9]*: pattern \*\*/\*.extra of rules/shell.md is not in"
restore

printf -- '- `**/*.extra`\n' >>"$agents/RULES.md"
expect_fail "pattern only in the index" "RULES.md:[0-9]*: pattern \*\*/\*.extra is not in rules/shell.md's paths"
restore
expect_pass "reverted again"

printf 'stray text\n' >>"$agents/RULES.md"
expect_fail "unreadable index line" "RULES.md:[0-9]*: cannot read this line"
restore

printf '## rules/shell.md is not a good heading\n' >>"$agents/RULES.md"
expect_fail "unreadable index heading" "RULES.md:[0-9]*: cannot read this heading"
restore

printf '* `**/*.extra`\n' >>"$agents/RULES.md"
expect_fail "index bullet in another form" "RULES.md:[0-9]*: cannot read this line"
restore

sed -i.bak 's|^  - "\*\*/\*.mk"$|  - **/*.mk|' "$agents/rules/shell.md"
rm "$agents/rules/shell.md.bak"
expect_fail "unreadable paths item" "shell.md:[0-9]*: cannot read this paths: item"
restore

printf -- '---\npaths:\n---\nbody\n' >"$agents/rules/ci.md"
expect_fail "empty paths list" "ci.md:[0-9]*: empty or missing paths: list"
restore

mv "$agents/RULES.md" "$agents/RULES.md.bak"
expect_fail "missing index" "RULES.md: missing"
mv "$agents/RULES.md.bak" "$agents/RULES.md"
expect_pass "index restored"

[ "$failures" -eq 0 ]
