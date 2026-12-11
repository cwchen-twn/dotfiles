#!/bin/bash
# Size budgets of the agent-config layers (#264): the always-loaded AGENTS.md, the path-scoped rule files, skills and
# agent definitions. A file over budget, a missing AGENTS.md, an empty layer or a rule file without `paths:`
# frontmatter fails with the file and its size. Usage: check-budgets.sh [root] (default: the repo root).
set -euo pipefail

root=${1:-.}
agents_dir=$root/home/dot_config/agents
status=0

fail() {
    echo "check-budgets: $*" >&2
    status=1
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

agents_md=$agents_dir/AGENTS.md
if [ -f "$agents_md" ]; then
    budget AGENTS.md 10240 "$agents_md"
else
    fail "$agents_md: missing"
fi

shopt -s nullglob
rules=("$agents_dir"/rules/*.md)
if [ ${#rules[@]} -eq 0 ]; then
    fail "$agents_dir/rules: no *.md rule files"
else
    budget "rule file" 4096 "${rules[@]}"
    for f in "${rules[@]}"; do
        rule_has_paths "$f" || fail "$f: no \`paths:\` in its frontmatter (it would load in every session)"
    done
fi

skills=("$agents_dir"/skills/*/SKILL.md)
if [ ${#skills[@]} -eq 0 ]; then
    fail "$agents_dir/skills: no */SKILL.md"
else
    budget SKILL.md 12288 "${skills[@]}"
fi

agent_defs=("$root"/home/dot_claude/agents/*)
if [ ${#agent_defs[@]} -eq 0 ]; then
    fail "$root/home/dot_claude/agents: no agent definitions"
else
    budget "agent definition" 8192 "${agent_defs[@]}"
fi

exit "$status"
