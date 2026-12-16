#!/bin/bash
# check-budgets.sh fails on each kind of violation and passes again once it is reverted: a scratch copy of the layers
# gets one mutation at a time (an oversized file per layer, a rule without `paths:`, a missing AGENTS.md, an empty
# rules dir) and one to the standard file the limits come from (an unknown key, a missing key, a duplicate ID, a missing
# budget rule), and the message has to name the file. The README's layer table has to agree with the standard file.
set -euo pipefail

src=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/home/dot_config/agents" "$tmp/home/dot_claude"
cp -R "$src/home/dot_config/agents/AGENTS.md" "$src/home/dot_config/agents/rules" "$src/home/dot_config/agents/skills" \
    "$tmp/home/dot_config/agents/"
cp "$src/home/dot_config/agents/standard.md" "$tmp/home/dot_config/agents/"
cp "$src/README.md" "$tmp/"
cp -R "$src/home/dot_claude/agents" "$tmp/home/dot_claude/"

agents=$tmp/home/dot_config/agents
failures=0

# expect <name> <pattern>: the check fails with a message that matches <pattern>
expect_fail() {
    local name=$1 pattern=$2 out
    if out=$("$src/scripts/check-budgets.sh" "$tmp" 2>&1); then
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
    if "$src/scripts/check-budgets.sh" "$tmp" >/dev/null 2>&1; then
        echo "ok      $1"
    else
        echo "not ok  $1: check fails on the unmutated copy" >&2
        failures=$((failures + 1))
    fi
}

# sedi <sed args> <file>: sed -i that both GNU and BSD sed accept (the repo's form, as in check-rules-index-test.sh)
sedi() {
    local f=${!#}
    sed -i.bak "$@"
    rm -f "$f.bak"
}

pad() { head -c "$2" /dev/zero | tr '\0' 'x' >>"$1"; } # pad <file> <bytes>

expect_pass "baseline"

pad "$agents/AGENTS.md" 10240
expect_fail "oversized AGENTS.md" "AGENTS.md: [0-9]* bytes, over"
cp "$src/home/dot_config/agents/AGENTS.md" "$agents/AGENTS.md"
expect_pass "AGENTS.md reverted"

pad "$agents/rules/ci.md" 4096
expect_fail "oversized rule" "rules/ci.md: [0-9]* bytes, over"
cp "$src/home/dot_config/agents/rules/ci.md" "$agents/rules/ci.md"
expect_pass "rule reverted"

printf '# no frontmatter\n' >"$agents/rules/new.md"
expect_fail "rule without frontmatter" "rules/new.md: no .paths:"
printf -- '---\ndescription: x\n---\nbody\n' >"$agents/rules/new.md"
expect_fail "rule with frontmatter but no paths" "rules/new.md: no .paths:"
printf -- '---\npaths:\n  - "**/*.x"\n---\nbody\n' >"$agents/rules/new.md"
expect_pass "rule with paths"
rm "$agents/rules/new.md"

pad "$agents/skills/checks/SKILL.md" 12288
expect_fail "oversized SKILL.md" "checks/SKILL.md: [0-9]* bytes, over"
cp "$src/home/dot_config/agents/skills/checks/SKILL.md" "$agents/skills/checks/SKILL.md"
expect_pass "SKILL.md reverted"

pad "$tmp/home/dot_claude/agents/implementer.md" 8192
expect_fail "oversized agent definition" "implementer.md: [0-9]* bytes, over"
cp "$src/home/dot_claude/agents/implementer.md" "$tmp/home/dot_claude/agents/implementer.md"
expect_pass "agent definition reverted"

mv "$agents/AGENTS.md" "$agents/AGENTS.md.bak"
expect_fail "missing AGENTS.md" "AGENTS.md: missing"
mv "$agents/AGENTS.md.bak" "$agents/AGENTS.md"

mv "$agents/rules" "$agents/rules.bak"
mkdir "$agents/rules"
expect_fail "empty rules dir" "no \*.md rule files"
rmdir "$agents/rules"
mv "$agents/rules.bak" "$agents/rules"
expect_pass "rules dir restored"

# the limits come from the standard file: lowering one changes what fails
std=$agents/standard.md
sedi '/^### budget.agents-md/,/^### /s/^- limit: .*/- limit: 100/' "$std"
expect_fail "limit read from standard.md" "AGENTS.md: [0-9]* bytes, over the AGENTS.md budget of 100"
cp "$src/home/dot_config/agents/standard.md" "$std"

sedi '/^### budget.rule/,/^### /s/^- source: /- sauce: /' "$std"
expect_fail "unknown key in standard.md" "unknown key sauce in rule budget.rule"
cp "$src/home/dot_config/agents/standard.md" "$std"

sedi '/^### budget.rule/,/^### /{/^- fix: /d}' "$std"
expect_fail "missing key in standard.md" "rule budget.rule lacks the required key fix"
cp "$src/home/dot_config/agents/standard.md" "$std"

sedi 's/^### budget.skill$/### budget.rule/' "$std"
expect_fail "duplicate ID in standard.md" "duplicate rule ID budget.rule"
cp "$src/home/dot_config/agents/standard.md" "$std"

sedi 's/^### budget.agent$/### budget.other/' "$std"
expect_fail "missing budget rule in standard.md" "no rule budget.agent"
cp "$src/home/dot_config/agents/standard.md" "$std"

sedi '/^### budget.agent$/,/^### /s/^- limit: .*/- limit: lots/' "$std"
expect_fail "non-numeric limit in standard.md" "rule budget.agent has no numeric limit"
cp "$src/home/dot_config/agents/standard.md" "$std"

mv "$std" "$std.bak"
expect_fail "missing standard.md" "standard.md: missing"
mv "$std.bak" "$std"
expect_pass "standard.md restored"

# README layer table <-> standard.md
layers() { "$src/scripts/check-readme-layers.sh" "$tmp" 2>&1; }
if out=$(layers); then echo "ok      README table agrees with standard.md"; else
    echo "not ok  README table vs standard.md: $out" >&2
    failures=$((failures + 1))
fi
expect_layers_fail() {
    local name=$1 pattern=$2 out
    if out=$(layers); then
        echo "not ok  $name: check passed on the mutation" >&2
        failures=$((failures + 1))
    elif ! grep -q -- "$pattern" <<<"$out"; then
        echo "not ok  $name: message lacks '$pattern': $out" >&2
        failures=$((failures + 1))
    else
        echo "ok      $name"
    fi
}
sedi 's/| 4 KB each |/| 5 KB each |/' "$tmp/README.md"
expect_layers_fail "README rule budget differs" "README row 'Path-scoped rules' says 5 KB each"
cp "$src/README.md" "$tmp/README.md"
sedi 's/| 12 KB, warning |/| none |/' "$tmp/README.md"
expect_layers_fail "README CLAUDE.md row says none" "row 'Repo .CLAUDE.md.': cannot read a size"
cp "$src/README.md" "$tmp/README.md"
sedi 's/| 12 KB, warning |/| 12 KB |/' "$tmp/README.md"
expect_layers_fail "README CLAUDE.md row lacks warning" "lacks 'warning'"
cp "$src/README.md" "$tmp/README.md"
sedi 's/^| Skills |/| Abilities |/' "$tmp/README.md"
expect_layers_fail "README row missing" "no row 'Skills'"
cp "$src/README.md" "$tmp/README.md"

[ "$failures" -eq 0 ]
