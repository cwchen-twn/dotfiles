#!/bin/bash
# agents-doctor reports drift from the shared agent and Makefile standard. Fixture repos are built under
# build/agents-doctor-fixture from scripts/fixtures/agents-doctor/, which holds verbatim copies of the CLAUDE.md, Makefile
# and renovate.json of the cwchen-twn/project-template repo (a repo that follows the standard: Git profile, contract
# targets, Renovate config). The drifting repos are that copy with one thing removed, added or padded; the work repos'
# shape (a Makefile without the contract targets, an oversized CLAUDE.md with no profile, a `git-skill`) is rebuilt with
# example names, since this repo is public. Dead `paths:` globs (repo and user-level rules, an unreadable item, no repo scanned) have their own fixtures. Every case asserts the exit status and a fragment of the output.
# A root scan also runs the PATH-shadow check, which calls chezmoi and reads PATH: every case runs with a stand-in
# `chezmoi` (it prints absolute paths, one per line, as `chezmoi managed --include files --path-style absolute` does and
# fails on any other arguments), a fixture HOME whose .local/bin holds the scripts it lists, and a PATH of the fixture
# dirs first, so a machine's deployed ~/.local/bin and CI's missing one change nothing.
#   scripts/check-agents-doctor.sh [path to agents-doctor]
# shellcheck disable=SC2016 # the Makefile fixtures hold literal $(...)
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
awk '/^## Git profile/ { exit } { print }' "$src/CLAUDE.md" >"$(r no-profile)/CLAUDE.md" # not sed -i: BSD sed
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
mk broken-makefile # an include that is not there
printf 'help:\n\t@true\ninclude missing.mk\n' >"$(r broken-makefile)/Makefile"
mk var-include # an include make would resolve, a -include of an optional file, a sinclude
printf 'include $(SNIPPET)\n' >"$(r var-include)/Makefile"
mk var-optional
{
    cat "$src/Makefile"
    printf -- '-include $(OPTIONAL) nothing.mk\nsinclude other.mk\n'
} >"$(r var-optional)/Makefile"
mk abs-include # an absolute include path
cp "$src/Makefile" "$fx/abs.mk"
printf 'include %s\n' "$fx/abs.mk" >"$(r abs-include)/Makefile"
mk guarded-include # make skips an include inside a false conditional
{
    cat "$src/Makefile"
    printf 'ifneq ($(wildcard local.mk),)\ninclude local.mk\nendif\n'
} >"$(r guarded-include)/Makefile"
mk phony-only # names only in .PHONY and prerequisites are not targets
printf '.PHONY: help init tidy lint test audit\nall: help init tidy lint test audit\nx := y\nx ::= y\nx ?= y\n' >"$(r phony-only)/Makefile"
mk double-colon
printf 'help init::\n\t@true\ntidy lint test audit :: x\n\t@true\n' >"$(r double-colon)/Makefile"
mk no-exec # make would run these; the script must not
{
    cat "$src/Makefile"
    printf 'VERSION := $(shell false)\nMARK := $(shell touch %s/marker)\n' "$fx"
} >"$(r no-exec)/Makefile"
mk folded-skill
mkdir -p "$(r folded-skill)/.claude/skills"/{folded,outside}
printf -- '---\nname: folded\ndescription: >-\n  Team\n  Git workflow for issues.\n---\n' >"$(r folded-skill)/.claude/skills/folded/SKILL.md"
printf -- '---\nname: outside\ndescription: A migration helper.\n---\nBody\ndescription: the git workflow\n' >"$(r folded-skill)/.claude/skills/outside/SKILL.md"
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
mkdir -p "$(r good-skills)/.claude/skills"/{commit-style,db-change,deploy}
printf -- '---\nname: deploy\ndescription: Deploy via the Makefile deploy target, then hand off to QA.\n---\n' >"$(r good-skills)/.claude/skills/deploy/SKILL.md"
printf -- '---\nname: commit-style\ndescription: Git workflow and commit messages of this repo.\n---\n' >"$(r good-skills)/.claude/skills/commit-style/SKILL.md"
printf -- '---\nname: db-change\ndescription: Write a migration.\n---\n' >"$(r good-skills)/.claude/skills/db-change/SKILL.md"
mk rules
mkdir -p "$(r rules)/.claude/rules"
printf -- '---\npaths:\n  - "**/*.go"\n---\n# Go\n' >"$(r rules)/.claude/rules/go.md"
printf -- '# Always loaded\n' >"$(r rules)/.claude/rules/always.md"
printf -- '---\ndescription: x\n---\n# No paths\n' >"$(r rules)/.claude/rules/nopaths.md"
touch "$(r rules)/main.go"
git -C "$(r rules)" add -A
# Dead globs: a repo rule with one live and one dead entry, an unreadable item, user-level rules (live, dead, unreadable).
mk dead-glob
mkdir -p "$(r dead-glob)/.claude/rules"
printf -- '---\npaths:\n  - "**/*.go"\n  - "src/{a,b}.py"\n  - "**/*.zzz"\n  - "src/{c,{d,e}}.rs"\n---\n# Go\n' >"$(r dead-glob)/.claude/rules/go.md"
mkdir -p "$(r dead-glob)/src"
touch "$(r dead-glob)/main.go" "$(r dead-glob)/src/b.py"
git -C "$(r dead-glob)" add -A
mk bad-item
mkdir -p "$(r bad-item)/.claude/rules"
printf -- '---\npaths:\n  - **/*.go\n---\n# Go\n' >"$(r bad-item)/.claude/rules/go.md"
mkdir -p "$fx/urules-live" "$fx/urules-dead" "$fx/urules-bad"
printf -- '---\npaths:\n  - "**/*.go"\n  - "**/hooks/**"\n---\n# Go\n' >"$fx/urules-live/go.md"
printf -- '---\npaths:\n  - "**/*.go"\n  - "**/*.zzz"\n---\n# Go\n' >"$fx/urules-dead/go.md"
printf -- '---\npaths:\n  - \x27**/*.go\x27\n---\n# Go\n' >"$fx/urules-bad/go.md"
# the user-level rules are checked on a root scan: a root holding one repo with tracked .go and hooks files
mkdir -p "$fx/uroot/ur/hooks" "$fx/fakegit/x/.git" "$fx/plain/.claude/rules"
git -C "$fx/uroot/ur" init -q
cp "$src"/CLAUDE.md "$src"/Makefile "$src"/renovate.json "$fx/uroot/ur/"
touch "$fx/uroot/ur/main.go" "$fx/uroot/ur/hooks/pre"
git -C "$fx/uroot/ur" add -A
printf -- '---\npaths:\n  - "**/*.go"\n---\n# Go\n' >"$fx/plain/.claude/rules/go.md"
mk inline-list
mkdir -p "$(r inline-list)/.claude/rules"
printf -- '---\npaths: ["**/*.go"]\n---\n# Go\n' >"$(r inline-list)/.claude/rules/go.md"
mk empty-list
mkdir -p "$(r empty-list)/.claude/rules"
printf -- '---\npaths:\n---\n# Go\n' >"$(r empty-list)/.claude/rules/go.md"
mkdir -p "$fx/urules-inline" "$fx/urules-empty" "$fx/urules-space"
printf -- '---\npaths: "**/*.go"\n---\n# Go\n' >"$fx/urules-inline/go.md"
printf -- '---\npaths:\n---\n# Go\n' >"$fx/urules-empty/go.md"
printf -- '---\npaths: \n  - "**/*.go"\n---\n# Go\n' >"$fx/urules-space/go.md"
# A worktree or a submodule (a .git file) is not a repo; a nested group is found.
mkdir -p "$fx/repos/clean/vendor/sublib"
printf 'gitdir: ../../.git/modules/sublib\n' >"$fx/repos/clean/vendor/sublib/.git"
mkdir -p "$fx/repos/clean/.claude/worktrees/1-x"
printf 'gitdir: elsewhere\n' >"$fx/repos/clean/.claude/worktrees/1-x/.git"
mkdir -p "$fx/group/sub/nested"
git -C "$fx/group/sub/nested" init -q
printf 'x\n' >"$fx/group/sub/nested/CLAUDE.md"
mkdir -p "$fx/empty"

# PATH-shadow check: a fixture HOME with three managed scripts, stand-in chezmoi variants, a dir that shadows one script.
home=$fx/home
mkdir -p "$home/.local/bin" "$fx/bin-ok" "$fx/bin-fail" "$fx/bin-empty" "$fx/shadow"
for n in tool-a tool-b tool-c; do
    printf '#!/bin/sh\n' >"$home/.local/bin/$n"
    chmod +x "$home/.local/bin/$n"
done
printf '#!/bin/sh\n' >"$fx/shadow/tool-b"
chmod +x "$fx/shadow/tool-b"
# unmanaged tool in the directory: never checked, even though another dir shadows it
printf '#!/bin/sh\n' >"$home/.local/bin/unmanaged"
chmod +x "$home/.local/bin/unmanaged"
printf '#!/bin/sh\n' >"$fx/shadow/unmanaged"
chmod +x "$fx/shadow/unmanaged"
cat >"$fx/bin-ok/chezmoi" <<'EOS'
#!/bin/sh
# the real command prints the absolute target path of each managed file, one per line
[ "$*" = "managed --include files --path-style absolute $HOME/.local/bin" ] || { echo "stand-in chezmoi: unexpected arguments: $*" >&2; exit 64; }
printf '%s\n' "$HOME/.local/bin/tool-a" "$HOME/.local/bin/tool-b" "$HOME/.local/bin/tool-c"
EOS
printf '#!/bin/sh\necho "chezmoi: source directory is not readable" >&2\nexit 1\n' >"$fx/bin-fail/chezmoi"
printf '#!/bin/sh\nexit 0\n' >"$fx/bin-empty/chezmoi"
chmod +x "$fx/bin-ok/chezmoi" "$fx/bin-fail/chezmoi" "$fx/bin-empty/chezmoi"
# a PATH with the tools the script needs and no chezmoi
mkdir -p "$fx/bin-nochezmoi"
for n in env bash awk git find sort mktemp rm dirname basename wc tr head grep cat sed mkdir; do
    ln -s "$(type -P "$n")" "$fx/bin-nochezmoi/$n"
done
# a root with one repo, so a root scan runs the machine-level checks and not only "no git checkout found"
base=$home/.local/bin:$fx/bin-ok:$PATH

fail=0
# t <name> <expected status> <expected output fragment> [VAR=value...] <args...> (HOME and PATH are the fixture's unless a VAR=value overrides)
t() {
    local name=$1 want=$2 frag=$3 out rc=0 envs=()
    shift 3
    while [[ ${1:-} =~ ^[A-Z_]+= ]]; do
        envs+=("$1")
        shift
    done
    out=$(env HOME="$home" PATH="$base" AGENTS_DOCTOR_SKILLS="$fx/skills" AGENTS_DOCTOR_ROOT="$fx/empty" AGENTS_DOCTOR_RULES="$fx/empty" ${envs[@]+"${envs[@]}"} "$script" "$@" 2>&1) || rc=$?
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
t broken-makefile 2 "ERROR broken-makefile makefile: include missing.mk in Makefile: no such file" "$(r broken-makefile)"
n broken-makefile "ok    broken-makefile makefile"
t var-include 2 "ERROR var-include makefile: cannot resolve include \$(SNIPPET)" "$(r var-include)"
t var-optional 0 "ok    var-optional makefile" "$(r var-optional)"
t abs-include 0 "ok    abs-include makefile" "$(r abs-include)"
t guarded-include 0 "ok    guarded-include makefile" "$(r guarded-include)"
t phony-only 1 "DRIFT phony-only makefile: missing target(s): help init tidy lint test audit" "$(r phony-only)"
t double-colon 0 "ok    double-colon makefile" "$(r double-colon)"
t no-exec 0 "ok    no-exec makefile" "$(r no-exec)"
[ ! -e "$fx/marker" ] || {
    echo "FAIL no-exec: the Makefile's \$(shell) ran" >&2
    fail=1
}
t folded-skill 1 "DRIFT folded-skill skills: repo skill folded duplicates git-flow" "$(r folded-skill)"
n folded-skill "skill outside"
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
t dead-glob 1 "DRIFT dead-glob rules: go.md paths entry **/*.zzz matches no tracked file" "$(r dead-glob)"
n dead-glob "paths entry **/*.go"
n dead-glob "paths entry src/{a,b}.py" # a brace group is live when one alternative matches
[[ $CASE_OUT == *"paths entry src/{c,{d,e}}.rs matches no tracked file"* ]] || {
    echo "FAIL dead-glob: nested brace group not flagged: $CASE_OUT" >&2
    fail=1
}
# the mutation reverted: the dead entry removed
printf -- '---\npaths:\n  - "**/*.go"\n  - "src/{a,b}.py"\n---\n# Go\n' >"$(r dead-glob)/.claude/rules/go.md"
t dead-glob-reverted 0 "ok    dead-glob rules" "$(r dead-glob)"
t bad-item 2 "ERROR bad-item rules: go.md:3: cannot read this paths: item" "$(r bad-item)"
n bad-item "ok    bad-item rules"
t inline-list 2 "ERROR inline-list rules: go.md:2: cannot read this paths line" "$(r inline-list)"
n inline-list "ok    inline-list rules"
t empty-list 2 "ERROR empty-list rules: go.md:3: empty paths: list" "$(r empty-list)"
n empty-list "ok    empty-list rules"
U="AGENTS_DOCTOR_ROOT=$fx/uroot"
t user-rules-live 0 "ok    $fx/urules-live rules" "$U" AGENTS_DOCTOR_RULES="$fx/urules-live"
t user-rules-dead 1 "DRIFT $fx/urules-dead rules: go.md paths entry **/*.zzz matches no tracked file in any scanned repo" "$U" AGENTS_DOCTOR_RULES="$fx/urules-dead"
n user-rules-dead "paths entry **/*.go"
t user-rules-bad 2 "ERROR $fx/urules-bad rules: go.md:3: cannot read this paths: item" "$U" AGENTS_DOCTOR_RULES="$fx/urules-bad"
t user-rules-inline 2 "ERROR $fx/urules-inline rules: go.md:2: cannot read this paths line" "$U" AGENTS_DOCTOR_RULES="$fx/urules-inline"
t user-rules-empty 2 "ERROR $fx/urules-empty rules: go.md:3: empty paths: list" "$U" AGENTS_DOCTOR_RULES="$fx/urules-empty"
t user-rules-space 2 "ERROR $fx/urules-space rules: go.md:2: cannot read this paths line" "$U" AGENTS_DOCTOR_RULES="$fx/urules-space"
n user-rules-inline "ok    $fx/urules-inline rules"
t user-rules-no-repo 2 "ERROR $fx/urules-live rules: no repo scanned" AGENTS_DOCTOR_RULES="$fx/urules-live"
n user-rules-no-repo "ok    $fx/urules-live rules"
# the PATH-shadow check: every managed script is the first match on PATH
t path-ok 0 "ok    $home/.local/bin path" "$U"
n path-ok "DRIFT"
# mutation: a same-named executable in a dir ahead of ~/.local/bin
t path-shadowed 1 "DRIFT $home/.local/bin path: tool-b resolves to $fx/shadow/tool-b, not $home/.local/bin/tool-b" "$U" PATH="$fx/shadow:$base"
n path-shadowed "ok    $home/.local/bin path"
n path-shadowed "tool-a resolves"
n path-shadowed "unmanaged"
# a script no PATH dir holds
t path-missing 1 "DRIFT $home/.local/bin path: tool-a is not on PATH (expected $home/.local/bin/tool-a)" "$U" PATH="$fx/bin-ok:/usr/bin:/bin"
n path-missing "ok    $home/.local/bin path"
# a managed script without the exec bit: type -P still prints it
chmod -x "$home/.local/bin/tool-c"
t path-not-executable 1 "DRIFT $home/.local/bin path: tool-c is not executable ($home/.local/bin/tool-c)" "$U"
n path-not-executable "ok    $home/.local/bin path"
chmod +x "$home/.local/bin/tool-c"
t path-chezmoi-fails 2 "ERROR $home/.local/bin path: chezmoi managed failed (exit 1): chezmoi: source directory is not readable" "$U" PATH="$home/.local/bin:$fx/bin-fail:$PATH"
n path-chezmoi-fails "ok    $home/.local/bin path"
t path-chezmoi-empty 2 "ERROR $home/.local/bin path: chezmoi lists no file managed in $home/.local/bin" "$U" PATH="$home/.local/bin:$fx/bin-empty:$PATH"
n path-chezmoi-empty "ok    $home/.local/bin path"
t path-no-chezmoi 2 "ERROR $home/.local/bin path: chezmoi is not on PATH" "$U" PATH="$home/.local/bin:$fx/bin-nochezmoi"
n path-no-chezmoi "ok    $home/.local/bin path"
# explicit repos: a machine-level check is not run against them
t path-args 0 "SKIP  $home/.local/bin path: scripts in PATH order are checked on a root scan" "$(r clean)"
n path-args "DRIFT"
n path-args "ok    $home/.local/bin path"
# a .git dir git cannot read is found by the scan but is not a scanned repo
t user-rules-broken-git 2 "ERROR $fx/urules-live rules: no repo scanned" AGENTS_DOCTOR_ROOT="$fx/fakegit" AGENTS_DOCTOR_RULES="$fx/urules-live"
t user-rules-bad-dir 2 "ERROR $fx/nope rules: rules directory $fx/nope is not a directory" "$U" AGENTS_DOCTOR_RULES="$fx/nope"
# explicit repos: the user-level rules are not checked (a repo lacks most file types), so the usual per-repo run is clean
t user-rules-args 0 "SKIP  $fx/urules-dead rules: user-level rules are checked on a root scan" AGENTS_DOCTOR_RULES="$fx/urules-dead" "$(r clean)"
n user-rules-args "DRIFT"
# a plain dir named as an argument: git cannot list it, so its repo rule is an ERROR, not an ok or a drift
t plain-dir 2 "ERROR plain rules: git cannot list the tracked files" "$fx/plain"
t missing-dir 2 "ERROR missing-dir repo: cannot read" "$fx/repos/missing-dir"
t no-shared-skills 2 "ERROR clean skills: shared skill git-flow not found" AGENTS_DOCTOR_SKILLS="$fx/empty" "$(r clean)"
n no-shared-skills "ok    clean skills"
t default-roots 2 "DRIFT nested profile" AGENTS_DOCTOR_ROOT="$fx/repos:$fx/group"
n default-roots "1-x"
n default-roots "sublib"
t empty-root 2 "no git checkout found" AGENTS_DOCTOR_ROOT="$fx/empty"
mkdir -p "$fx/home/Documents/Gitea/only"
git -C "$fx/home/Documents/Gitea/only" init -q
t default-root-skip 1 "SKIP  $fx/home/Documents/Gitlab root: default root" HOME="$fx/home" AGENTS_DOCTOR_ROOT=
n default-root-skip "ERROR"
t bad-root 2 "ERROR $fx/nope root: root $fx/nope is not a directory" AGENTS_DOCTOR_ROOT="$fx/nope"
mkdir -p "$fx/locked/a/locked" "$fx/locked/b"
git -C "$fx/locked/b" init -q
if [ "$(id -u)" = 0 ]; then
    echo "skip unreadable-subdir: root reads a mode-000 dir (CI container)"
else
    chmod 000 "$fx/locked/a/locked"
    t unreadable-subdir 2 "ERROR $fx/locked root: find could not read all of $fx/locked" AGENTS_DOCTOR_ROOT="$fx/locked"
    n unreadable-subdir "0 error"
    chmod 755 "$fx/locked/a/locked"
fi
t help 0 "agents-doctor [<repo-checkout>...]" --help

exit "$fail"
