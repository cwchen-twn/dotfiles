#!/bin/bash
# Size budgets of the agent-config layers (#264): the always-loaded AGENTS.md, the path-scoped rule files, skills and
# agent definitions. A file over budget, a missing AGENTS.md, an empty layer or a rule file without `paths:`
# frontmatter fails with the file and its size. The four limits come from the budget.* rules of the standard file
# (home/dot_config/agents/standard.md); the file is read strictly: an unknown key, a missing required key, a duplicate
# ID or a budget rule without a numeric limit is an error. Usage: check-budgets.sh [root] (default: the repo root).
set -euo pipefail

root=${1:-.}
agents_dir=$root/home/dot_config/agents
status=0

fail() {
    echo "check-budgets: $*" >&2
    status=1
}

# standard_limits <file>: print "<rule id> <limit>" for each budget.* rule; any malformed section goes to stderr as
# "<file>:<line>: <why>" and the exit status is 1
standard_limits() {
    awk -v f="$1" '
        function bad(why) { printf "%s:%d: %s\n", f, NR, why > "/dev/stderr"; rc = 1 }
        function close_rule(   k) {
            if (id == "") return
            for (k in req) if (!(k in seen)) bad("rule " id " lacks the required key " k)
            if (scope == "repo" && !("levels" in seen)) bad("rule " id " is a repo rule and lacks the key levels")
            if (id ~ /^budget\./) {
                if (!(seen["limit"] && lim ~ /^[0-9]+$/)) bad("rule " id " has no numeric limit")
                else print id, lim
            }
        }
        BEGIN {
            split("scope severity source added why fix", r, " "); for (i in r) req[r[i]] = 1
            split("scope levels severity limit source added why fix", a, " "); for (i in a) allowed[a[i]] = 1
        }
        /^### / {
            close_rule(); id = substr($0, 5); delete seen; lim = ""; scope = ""
            if (id in ids) bad("duplicate rule ID " id)
            ids[id] = 1; n++; next
        }
        id != "" && /^- / {
            if (!match($0, /^- [a-z]+: /)) { bad("cannot read this line (expected `- key: value`)"); next }
            k = substr($0, 3, RLENGTH - 4)
            if (!(k in allowed)) { bad("unknown key " k " in rule " id); next }
            if (k in seen) bad("key " k " twice in rule " id)
            seen[k] = 1
            if (k == "limit") lim = substr($0, RLENGTH + 1)
            if (k == "scope") scope = substr($0, RLENGTH + 1)
            next
        }
        id == "" && /^- / { bad("a key line before the first ### section"); next }
        END { close_rule(); if (!n) bad("no ### rule sections"); exit rc }
    ' "$1"
}

size() { wc -c <"$1" | tr -d ' '; }

# budget <label> <max bytes> <file>...: every file at most <max> bytes
budget() {
    local label=$1 max=$2 f n
    shift 2
    for f in "$@"; do
        n=$(size "$f")
        if [ "$n" -gt "$max" ]; then
            fail "$f: $n bytes, over the $label budget of $max"
        fi
    done
}

# rule_has_paths <file>: the first line is ---, and `paths:` is a key of the frontmatter that follows
rule_has_paths() {
    awk 'NR == 1 { if ($0 != "---") exit 1; next }
         $0 == "---" { exit found ? 0 : 1 }
         /^paths:/ { found = 1 }
         END { if (!found) exit 1 }' "$1"
}

standard=$agents_dir/standard.md
if [ ! -f "$standard" ]; then
    echo "check-budgets: $standard: missing" >&2
    exit 1
fi
limits=$(standard_limits "$standard") || {
    echo "check-budgets: ERROR: $standard cannot be read as a standard file" >&2
    exit 1
}
# limit_of <rule id>: the limit of a budget rule; a missing rule is an error (bash 3.2 has no associative arrays)
limit_of() {
    local n
    n=$(awk -v id="$1" '$1 == id { print $2 }' <<<"$limits")
    [ -n "$n" ] || {
        echo "check-budgets: ERROR: $standard has no rule $1" >&2
        exit 1
    }
    echo "$n"
}
l_agents_md=$(limit_of budget.agents-md)
l_rule=$(limit_of budget.rule)
l_skill=$(limit_of budget.skill)
l_agent=$(limit_of budget.agent)

agents_md=$agents_dir/AGENTS.md
if [ -f "$agents_md" ]; then
    budget AGENTS.md "$l_agents_md" "$agents_md"
else
    fail "$agents_md: missing"
fi

shopt -s nullglob
rules=("$agents_dir"/rules/*.md)
if [ ${#rules[@]} -eq 0 ]; then
    fail "$agents_dir/rules: no *.md rule files"
else
    budget "rule file" "$l_rule" "${rules[@]}"
    for f in "${rules[@]}"; do
        rule_has_paths "$f" || fail "$f: no \`paths:\` in its frontmatter (it would load in every session)"
    done
fi

skills=("$agents_dir"/skills/*/SKILL.md)
if [ ${#skills[@]} -eq 0 ]; then
    fail "$agents_dir/skills: no */SKILL.md"
else
    budget SKILL.md "$l_skill" "${skills[@]}"
fi

agent_defs=("$root"/home/dot_claude/agents/*)
if [ ${#agent_defs[@]} -eq 0 ]; then
    fail "$root/home/dot_claude/agents: no agent definitions"
else
    budget "agent definition" "$l_agent" "${agent_defs[@]}"
fi

exit "$status"
