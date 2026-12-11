#!/bin/bash
# The file-type rules index (home/dot_config/agents/RULES.md) and the rule files' `paths:` frontmatter agree (#270): a
# rule file missing from the index, a section with no rule file, and a pattern in only one of the two fail, naming the
# file and line. A line either side can't be read fails too: it never counts as "nothing to check".
# Usage: check-rules-index.sh [root] (default: the repo root).
set -euo pipefail

root=${1:-.}
agents_dir=$root/home/dot_config/agents
index=$agents_dir/RULES.md
status=0

fail() {
    echo "check-rules-index: $*" >&2
    status=1
}

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# rule_patterns <file>: print "<pattern>\t<file>:<line>" for each item of the frontmatter's paths: list; unreadable
# lines go to stderr as "<file>:<line>: <why>" and the exit status is 1
rule_patterns() {
    awk -v f="$1" '
        function bad(why) { printf "%s:%d: %s\n", f, NR, why > "/dev/stderr"; rc = 1 }
        NR == 1 { if ($0 != "---") { bad("frontmatter does not start on line 1"); exit rc }; infm = 1; next }
        !infm { next }
        $0 == "---" { closed = 1; exit }
        $0 == "paths:" { inpaths = 1; next }
        /^[A-Za-z_-]+:/ { inpaths = 0; next }
        inpaths {
            if (match($0, /^  - "[^"]+"$/)) { n++; print substr($0, 6, length($0) - 6) "\t" f ":" NR }
            else bad("cannot read this paths: item (expected `  - \"pattern\"`)")
            next
        }
        { bad("cannot read this frontmatter line") }
        END {
            if (!closed) bad("frontmatter is not closed")
            if (!n) bad("empty or missing paths: list")
            exit rc
        }' "$1"
}

# index_patterns <file>: print "<rule>\t<pattern>\t<file>:<line>" per bullet; "SECTION\t<rule>\t<file>:<line>" per
# heading; unreadable lines go to stderr as above
index_patterns() {
    awk -v f="$1" '
        function bad(why) { printf "%s:%d: %s\n", f, NR, why > "/dev/stderr"; rc = 1 }
        !started { if ($0 ~ /^## /) started = 1; else next }
        $0 == "" { next }
        /^## / {
            if (match($0, /^## rules\/[a-z0-9-]+\.md(: .+)?$/)) {
                rule = $2; sub(/:$/, "", rule); sub(/^rules\//, "", rule)
                if (rule in seen) bad("a second section for " rule)
                seen[rule] = 1
                print "SECTION\t" rule "\t" f ":" NR
            } else { rule = ""; bad("cannot read this heading (expected `## rules/<name>.md: <topic>`)") }
            next
        }
        /^- `[^`]+`$/ { if (rule == "") bad("a pattern outside a rule section"); else print rule "\t" substr($0, 4, length($0) - 4) "\t" f ":" NR; next }
        { bad("cannot read this line (expected a heading, a blank line or a `- `pattern`` bullet)") }
        END { if (!started) { print f ": no `## rules/...` section" > "/dev/stderr"; rc = 1 }; exit rc }' "$1"
}

if [ ! -f "$index" ]; then
    echo "check-rules-index: $index: missing" >&2
    exit 1
fi

: >"$tmp/rules.tsv"
: >"$tmp/unreadable"
shopt -s nullglob
rule_files=("$agents_dir"/rules/*.md)
if [ ${#rule_files[@]} -eq 0 ]; then
    fail "$agents_dir/rules: no *.md rule files"
fi
for f in "${rule_files[@]}"; do
    name=$(basename "$f")
    if rule_patterns "$f" >"$tmp/one.tsv" 2>"$tmp/err"; then
        awk -F'\t' -v r="$name" '{ print r "\t" $1 "\t" $2 }' "$tmp/one.tsv" >>"$tmp/rules.tsv"
    else
        status=1
        echo "$name" >>"$tmp/unreadable"
        sed 's/^/check-rules-index: /' "$tmp/err" >&2
    fi
done

if index_patterns "$index" >"$tmp/index.tsv" 2>"$tmp/err"; then :; else
    status=1
    sed 's/^/check-rules-index: /' "$tmp/err" >&2
fi

# every rule file has a section, and every section a rule file
for f in "${rule_files[@]}"; do
    name=$(basename "$f")
    grep -q -F "SECTION	$name	" "$tmp/index.tsv" || fail "$index: no section for rules/$name"
done
while IFS=$'\t' read -r _ name loc; do
    [ -f "$agents_dir/rules/$name" ] || fail "$loc: section for rules/$name, which does not exist"
done < <(grep '^SECTION	' "$tmp/index.tsv" || true)

# every pattern in both places, both directions
while IFS=$'\t' read -r name pattern loc; do
    grep -q -F -x -e "$name	$pattern" <(cut -f1,2 "$tmp/index.tsv") \
        || fail "$loc: pattern $pattern of rules/$name is not in $index"
done <"$tmp/rules.tsv"
while IFS=$'\t' read -r name pattern loc; do
    [ "$name" = SECTION ] && continue
    grep -q -F -x -e "$name" "$tmp/unreadable" && continue # already reported as unreadable
    grep -q -F -x -e "$name	$pattern" <(cut -f1,2 "$tmp/rules.tsv") \
        || fail "$loc: pattern $pattern is not in rules/$name's paths:"
done <"$tmp/index.tsv"

exit "$status"
