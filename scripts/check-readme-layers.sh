#!/bin/bash
# The README's "Agent config layers" table and the standard file (home/dot_config/agents/standard.md) state the same
# limits (#416): each row's budget, in KB, equals the limit of its rule, and the repo CLAUDE.md row says "warning" as
# its rule's severity does. A row, rule or limit that can't be read fails too, never counting as "nothing to check".
# Usage: check-readme-layers.sh [root] (default: the repo root).
# shellcheck disable=SC2016 # the backticks in the README row names are literal
set -euo pipefail

root=${1:-.}
standard=$root/home/dot_config/agents/standard.md
readme=$root/README.md
status=0

fail() {
    echo "check-readme-layers: $*" >&2
    status=1
}

[ -f "$standard" ] || {
    echo "check-readme-layers: $standard: missing" >&2
    exit 1
}
[ -f "$readme" ] || {
    echo "check-readme-layers: $readme: missing" >&2
    exit 1
}

# rule_field <id> <key>: the value of a key in a rule's section of the standard file
rule_field() {
    awk -v id="$1" -v key="$2" '
        /^### / { insec = (substr($0, 5) == id); next }
        insec && index($0, "- " key ": ") == 1 { print substr($0, length(key) + 5); exit }
    ' "$standard"
}

# row_budget <layer cell prefix>: the Budget cell of the README table row whose first cell starts with the prefix
row_budget() {
    awk -F'|' -v p="$1" '
        /^### Agent config layers/ { intable = 1; next }
        intable && /^### / { exit }
        intable && /^\|/ { c = $2; gsub(/^ +| +$/, "", c); if (index(c, p) == 1) { b = $(NF - 1); gsub(/^ +| +$/, "", b); print b; exit } }
    ' "$readme"
}

# check_row <layer prefix> <rule id>
check_row() {
    local cell limit want
    cell=$(row_budget "$1")
    limit=$(rule_field "$2" limit)
    if [ -z "$cell" ]; then
        fail "$readme: no row '$1' in the Agent config layers table"
        return
    fi
    if ! [[ $limit =~ ^[0-9]+$ ]]; then
        fail "$standard: rule $2 has no numeric limit"
        return
    fi
    if ! [[ $cell =~ ^([0-9]+)\ KB ]]; then
        fail "$readme: row '$1': cannot read a size in KB from '$cell'"
        return
    fi
    want=$((BASH_REMATCH[1] * 1024))
    [ "$want" -eq "$limit" ] || fail "README row '$1' says $cell ($want bytes), $2 in standard.md says $limit"
}

check_row '`AGENTS.md`' budget.agents-md
check_row 'Path-scoped rules' budget.rule
check_row 'Skills' budget.skill
check_row 'Agent definitions' budget.agent
check_row 'Repo `CLAUDE.md`' claude-md.size
if [ "$(rule_field claude-md.size severity)" = warn ]; then
    [[ $(row_budget 'Repo `CLAUDE.md`') == *warning* ]] || fail "README row 'Repo CLAUDE.md' lacks 'warning', claude-md.size is a warning"
else
    fail "$standard: claude-md.size is not severity warn, so the README row needs another wording"
fi
exit "$status"
