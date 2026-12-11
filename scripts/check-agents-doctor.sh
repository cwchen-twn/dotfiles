#!/bin/bash
# agents-doctor reports drift from the shared agent and Makefile standard. Fixture repos are built under
# build/agents-doctor-fixture from scripts/fixtures/agents-doctor/, which holds verbatim copies of the CLAUDE.md, Makefile
# and renovate.json of the cwchen-twn/project-template repo (a repo that follows the standard: Git profile, contract
# targets, Renovate config). The drifting repos are that copy with one thing removed, added or padded; the work repos'
# shape (a Makefile without the contract targets, an oversized CLAUDE.md with no profile, a `git-skill`) is rebuilt with
# example names, since this repo is public. Every case asserts the exit status and a fragment of the output.
#   scripts/check-agents-doctor.sh [path to agents-doctor]
set -euo pipefail

# A git hook exports GIT_DIR and friends, which would send the fixtures' git calls to the real repository.
while IFS= read -r v; do unset "$v"; done < <(compgen -e | grep '^GIT_' || true)

script=${1:-home/dot_local/bin/executable_agents-doctor}
[ -x "$script" ] || {
    echo "check-agents-doctor: $script is not an executable file" >&2
    exit 1
}
script=$(cd "$(dirname "$script")" && pwd)/$(basename "$script")

src=$PWD/scripts/fixtures/agents-doctor
fx=$PWD/build/agents-doctor-fixture
rm -rf "$fx"
mkdir -p "$fx/repos" "$fx/skills"

# The shared skills the script reads (names only matter).
for s in git-flow makefile handoff; do
    mkdir -p "$fx/skills/$s"
    printf -- '---\nname: %s\ndescription: stub\n---\n' "$s" >"$fx/skills/$s/SKILL.md"
done

mk() { # mk <name>: a checkout that follows the standard
    mkdir -p "$fx/repos/$1"
    git -C "$fx/repos/$1" init -q
    cp "$src"/CLAUDE.md "$src"/Makefile "$src"/renovate.json "$fx/repos/$1/"
}
r() { echo "$fx/repos/$1"; }

mk clean
mk no-profile
sed -i '/^## Git profile/,$d' "$(r no-profile)/CLAUDE.md"
mk agents-md-profile
mv "$(r agents-md-profile)/CLAUDE.md" "$(r agents-md-profile)/AGENTS.md"
mk no-renovate
rm "$(r no-renovate)/renovate.json"
mk no-makefile
rm "$(r no-makefile)/Makefile"
mk half-makefile
printf 'help:\n\t@echo hi\nlint:\n\t@true\ntest:\n\t@true\n' >"$(r half-makefile)/Makefile"
mk included-makefile # the targets come from an included file
printf 'include base.mk\n' >"$(r included-makefile)/Makefile"
cp "$src/Makefile" "$(r included-makefile)/base.mk"
mk broken-makefile
printf 'help:\n\t@true\nthis is not make\n' >"$(r broken-makefile)/Makefile"
mk big-claude
awk 'BEGIN { for (i = 0; i < 400; i++) print "Padding line " i " to push CLAUDE.md past the 12 KB budget of the standard." }' >>"$(r big-claude)/CLAUDE.md"
mk no-claude
rm "$(r no-claude)/CLAUDE.md"
mk dup-skill
mkdir -p "$(r dup-skill)/.claude/skills"/{git-skill,commit-style,openspec-propose,db-change,my-flow}
printf -- '---\nname: git-skill\ndescription: Git and GitLab workflow of the project.\n---\n' >"$(r dup-skill)/.claude/skills/git-skill/SKILL.md"
printf -- '---\nname: commit-style\ndescription: Git workflow and commit messages of this repo.\n---\n' >"$(r dup-skill)/.claude/skills/commit-style/SKILL.md"
printf -- '---\nname: openspec-propose\ndescription: Propose a change.\n---\n' >"$(r dup-skill)/.claude/skills/openspec-propose/SKILL.md"
printf -- '---\nname: db-change\ndescription: Write a migration.\n---\n' >"$(r dup-skill)/.claude/skills/db-change/SKILL.md"
printf -- '---\nname: my-flow\ndescription: The team git workflow: issue to branch to MR.\n---\n' >"$(r dup-skill)/.claude/skills/my-flow/SKILL.md"
mk good-skills
mkdir -p "$(r good-skills)/.claude/skills"/{commit-style,db-change}
printf -- '---\nname: commit-style\ndescription: Git workflow and commit messages of this repo.\n---\n' >"$(r good-skills)/.claude/skills/commit-style/SKILL.md"
printf -- '---\nname: db-change\ndescription: Write a migration.\n---\n' >"$(r good-skills)/.claude/skills/db-change/SKILL.md"
mk rules
mkdir -p "$(r rules)/.claude/rules"
printf -- '---\npaths:\n  - "**/*.go"\n---\n# Go\n' >"$(r rules)/.claude/rules/go.md"
printf -- '# Always loaded\n' >"$(r rules)/.claude/rules/always.md"
printf -- '---\ndescription: x\n---\n# No paths\n' >"$(r rules)/.claude/rules/nopaths.md"
# A worktree is not a repo; a nested group is found.
mkdir -p "$fx/repos/clean/.claude/worktrees/1-x"
printf 'gitdir: elsewhere\n' >"$fx/repos/clean/.claude/worktrees/1-x/.git"
mkdir -p "$fx/group/sub/nested"
git -C "$fx/group/sub/nested" init -q
printf 'x\n' >"$fx/group/sub/nested/CLAUDE.md"
mkdir -p "$fx/empty"

fail=0
# t <name> <expected status> <expected output fragment> [VAR=value...] <args...>
t() {
    local name=$1 want=$2 frag=$3 out rc=0 envs=()
    shift 3
    while [[ ${1:-} =~ ^[A-Z_]+= ]]; do
        envs+=("$1")
        shift
    done
    out=$(env AGENTS_DOCTOR_SKILLS="$fx/skills" AGENTS_DOCTOR_ROOT="$fx/empty" ${envs[@]+"${envs[@]}"} "$script" "$@" 2>&1) || rc=$?
    CASE_OUT=$out
    if [ "$rc" != "$want" ]; then
        echo "FAIL $name: exit $rc, expected $want: $out" >&2
        fail=1
    elif [ -z "$frag" ] || [[ $out != *"$frag"* ]]; then
        echo "FAIL $name: output lacks '$frag': $out" >&2
        fail=1
    else
        echo "ok   $name"
    fi
}
# n <name>: the last case's output must not hold the fragment
n() {
    if [[ $CASE_OUT == *"$2"* ]]; then
        echo "FAIL $1: output holds '$2': $CASE_OUT" >&2
        fail=1
    fi
}

t clean 0 "0 drift, 0 error" "$(r clean)"
for c in profile makefile renovate claude-md skills rules; do
    [[ $CASE_OUT == *"ok    clean $c"* ]] || {
        echo "FAIL clean: no 'ok    clean $c': $CASE_OUT" >&2
        fail=1
    }
done
t no-profile 1 "DRIFT no-profile profile: no '## Git profile'" "$(r no-profile)"
t agents-md-profile 0 "ok    agents-md-profile profile" "$(r agents-md-profile)"
t no-renovate 1 "DRIFT no-renovate renovate: no renovate.json" "$(r no-renovate)"
t no-makefile 1 "DRIFT no-makefile makefile: no Makefile" "$(r no-makefile)"
t half-makefile 1 "DRIFT half-makefile makefile: missing target(s): init tidy audit" "$(r half-makefile)"
t included-makefile 0 "ok    included-makefile makefile" "$(r included-makefile)"
t broken-makefile 2 "ERROR broken-makefile makefile: make cannot read Makefile" "$(r broken-makefile)"
n broken-makefile "ok    broken-makefile makefile"
t big-claude 1 "DRIFT big-claude claude-md:" "$(r big-claude)"
t no-claude 1 "SKIP  no-claude claude-md: no CLAUDE.md" "$(r no-claude)"
t dup-skill 1 "DRIFT dup-skill skills: repo skill git-skill duplicates git-flow" "$(r dup-skill)"
n dup-skill "skill commit-style"
n dup-skill "skill openspec-propose"
n dup-skill "skill db-change"
[[ $CASE_OUT == *"skill my-flow duplicates git-flow"* ]] || {
    echo "FAIL dup-skill: my-flow (by description) not flagged: $CASE_OUT" >&2
    fail=1
}
t good-skills 0 "ok    good-skills skills" "$(r good-skills)"
t rules 1 "DRIFT rules rules: always.md has no 'paths:'" "$(r rules)"
[[ $CASE_OUT == *"nopaths.md has no 'paths:'"* ]] || {
    echo "FAIL rules: nopaths.md not flagged: $CASE_OUT" >&2
    fail=1
}
n rules "go.md has no"
t missing-dir 2 "ERROR missing-dir repo: cannot read" "$fx/repos/missing-dir"
t no-shared-skills 2 "ERROR clean skills: shared skill git-flow not found" AGENTS_DOCTOR_SKILLS="$fx/empty" "$(r clean)"
n no-shared-skills "ok    clean skills"
t default-roots 2 "DRIFT nested profile" AGENTS_DOCTOR_ROOT="$fx/repos:$fx/group"
n default-roots "1-x"
t empty-root 2 "no git checkout found" AGENTS_DOCTOR_ROOT="$fx/empty"
t bad-root 2 "ERROR $fx/nope root: root $fx/nope is not a directory" AGENTS_DOCTOR_ROOT="$fx/nope"
t help 0 "agents-doctor [<repo-checkout>...]" --help

exit "$fail"
