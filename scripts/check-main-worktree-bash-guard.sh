#!/bin/bash
# The main-worktree-bash-guard hook asks when a Bash command that is known to write (a package manager, make tidy,
# git add, git commit, sed -i, a redirect into a file) runs in the main checkout of a repo with a `## Git profile`,
# and passes everything else: read-only commands, anything in a linked worktree, a repo without a profile, a
# directory outside any repo. The Edit/Write guard shares its detection (main-worktree-lib.sh), so a few cases check
# that one too.
# A fixture repo (profile, main checkout plus a linked worktree), a repo without a profile and a plain directory are
# built under build/main-worktree-bash-guard-fixture. The hook input is the sanitized capture of a real PreToolUse
# call (scripts/fixtures/pretooluse-bash.json) with cwd and tool_input.command filled in. The commands are taken from
# real sessions. A case that cannot run (no jq, no hook) fails.
#   scripts/check-main-worktree-bash-guard.sh [path to the Bash hook]
# The single-quoted strings below hold literal $ and backticks on purpose.
# shellcheck disable=SC2016
set -euo pipefail

# A git hook exports GIT_DIR and friends, which would send the fixture's git calls to the real repository.
while IFS= read -r v; do unset "$v"; done < <(compgen -e | grep '^GIT_' || true)

hook=${1:-home/dot_claude/hooks/executable_main-worktree-bash-guard.sh}
edit_hook=$(dirname "$hook")/executable_main-worktree-guard.sh
template=scripts/fixtures/pretooluse-bash.json
for f in "$hook" "$edit_hook"; do
    [ -f "$f" ] || {
        echo "check-main-worktree-bash-guard: $f is not a file" >&2
        exit 1
    }
done
[ -f "$template" ] || {
    echo "check-main-worktree-bash-guard: $template is missing" >&2
    exit 1
}
command -v jq >/dev/null || {
    echo "check-main-worktree-bash-guard: jq is missing" >&2
    exit 1
}
abs() { echo "$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"; }
hook=$(abs "$hook")
edit_hook=$(abs "$edit_hook")
template=$(abs "$template")

fx=$PWD/build/main-worktree-bash-guard-fixture
rm -rf "$fx"
mkdir -p "$fx/home" "$fx/repo" "$fx/noprofile" "$fx/plain" "$fx/stubbin"
# The user's global git config and hooks must not reach the fixture.
export HOME=$fx/home GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
g() { git -C "$1" -c core.hooksPath=/dev/null "${@:2}"; }
for r in repo noprofile; do
    g "$fx/$r" init -q -b main
    g "$fx/$r" config user.email fixture@example.org
    g "$fx/$r" config user.name fixture
done
printf '# fixture\n\n## Git profile\n\n```text\ndefault-branch: main\n```\n' >"$fx/repo/CLAUDE.md"
printf '# no profile here\n' >"$fx/noprofile/CLAUDE.md"
for r in repo noprofile; do
    g "$fx/$r" add -A
    g "$fx/$r" commit -q -m init
done
g "$fx/repo" worktree add -q -b 1-issue "$fx/repo/.claude/worktrees/1-issue"
main=$fx/repo
wt=$fx/repo/.claude/worktrees/1-issue
np=$fx/noprofile
plain=$fx/plain
mkdir -p "$main/build"

# A stub git that finds a toplevel but fails on everything else: the hook fails mid-way.
printf '#!/bin/sh\ncase "$*" in *--show-toplevel*) echo /nowhere ;; *) exit 1 ;; esac\n' >"$fx/stubbin/git"
chmod +x "$fx/stubbin/git"

fail=0
# decision <output>: ask, deny or none
decision() {
    local out=$1
    if [ -z "$out" ]; then
        echo none
    elif [ -n "$(jq -r '.hookSpecificOutput.permissionDecisionReason // empty' <<<"$out" 2>/dev/null)" ]; then
        jq -r '.hookSpecificOutput.permissionDecision' <<<"$out"
    else
        echo "unreadable: $out"
    fi
}
check() { # check <name> <want> <hook> <input JSON> [env var=value]...
    local name=$1 want=$2 h=$3 input=$4 out rc=0 got
    shift 4
    out=$(printf '%s' "$input" | env "$@" bash "$h" 2>/dev/null) || rc=$?
    if [ "$rc" != 0 ]; then
        echo "FAIL $name: hook exit $rc: $out" >&2
        fail=1
        return
    fi
    got=$(decision "$out")
    if [ "$got" != "$want" ]; then
        echo "FAIL $name: got $got, expected $want: $(printf '%s' "$input" | jq -r '.tool_input.command // .tool_input.file_path')" >&2
        fail=1
    else
        echo "ok   $name"
    fi
}
# t <name> <ask|none> <cwd> <command> [env var=value]...
t() {
    local name=$1 want=$2 cwd=$3 cmd=$4
    shift 4
    check "$name" "$want" "$hook" "$(jq -c --arg c "$cmd" --arg d "$cwd" '.cwd = $d | .tool_input.command = $c' "$template")" "$@" X=1
}

# Writers in the main checkout: ask.
t incident-corepack ask "$main" "corepack use pnpm@12.21.0"
t pnpm ask "$main" "pnpm install"
t npm ask "$main" "npm ci --ignore-scripts"
t npx ask "$main" "npx prettier --write ."
t uv ask "$main" "uv sync"
t pip ask "$main" "pip install -r requirements.txt"
t pip3 ask "$main" "pip3 install x"
t make-tidy ask "$main" "make tidy >/dev/null 2>&1; echo tidy rc=\$?; git diff --stat"
t make-tidy-plain ask "$main" "make tidy"
t make-j-tidy ask "$main" "make -j4 tidy lint"
t git-add ask "$main" "git add home/dot_claude/hooks/executable_main-worktree-guard.sh"
t git-add-all ask "$main" "git add -A && git status --short | awk '{print \$1, \$2}' | sort -k2"
t git-commit ask "$main" "git commit -F build/commit-msg.txt"
t git-commit-amend ask "$main" "git commit -a --amend --no-edit -q && git log -1 --oneline"
t git-commit-quiet ask "$main" "git commit -q -F build/msg.txt 2>&1 | grep -v Passed\\|Skipped"
t git-commit-heredoc ask "$main" $'git commit -m "$(cat <<\'EOF\'\nfix(x): y\n\nmake tidy\nEOF\n)"'
t git-dash-c-commit ask "$main" "git -c user.name=x commit -m msg"
t git-dash-C-main ask "$plain" "git -C $main add CLAUDE.md"
t rtk-git-add ask "$main" "rtk git add CLAUDE.md"
t rtk-proxy-commit ask "$main" "rtk proxy git commit -m x"
t mise-exec-make ask "$main" "mise exec -- make tidy"
t var-prefix ask "$main" "FOO=1 pnpm install"
t sed-i ask "$main" "sed -i '/  - \"\\*\\*\\/\\*.md.tmpl\"/d' .markdownlint-cli2.yaml && git diff --stat && cat .markdownlint-cli2.yaml"
t sed-i-bak ask "$main" "sed -i.bak s/a/b/ CLAUDE.md"
t sed-Ei ask "$main" "sed -Ei s/a/b/ CLAUDE.md"
t sed-ni ask "$main" "sed -ni 1p CLAUDE.md"
t sed-in-place ask "$main" "sed --in-place s/a/b/ CLAUDE.md"
t sed-in-place-bak ask "$main" "sed --in-place=.bak s/a/b/ CLAUDE.md"
t redirect ask "$main" "echo hi > notes.txt"
t redirect-append ask "$main" "echo hi >> notes.txt"
t redirect-amp ask "$main" "make lint &> out.log"
t redirect-fd1 ask "$main" "echo hi 1>out.log"
t redirect-build ask "$main" "git log --oneline > build/log.txt"
t redirect-abs ask "$plain" "echo hi > $main/notes.txt"
t redirect-new-dir ask "$main" "echo hi > newdir/sub/file.txt"
t redirect-glued ask "$main" "echo hi>notes.txt"
t cd-main-then-writer ask "$plain" "cd $main && git add CLAUDE.md"
t cd-semicolon ask "$plain" "cd $main; make tidy"
t cd-relative ask "$main/build" "cd .. && make tidy"
t cd-var-keeps-cwd ask "$main" 'cd "$WT" && make tidy'
t subshell ask "$main" 'echo $(make tidy)'
t loop ask "$main" 'for f in a b; do sed -i s/a/b/ $f; done'
t second-segment ask "$main" "git status && git add CLAUDE.md"
# Anything in the linked worktree, or without a profile, or outside a repo: none.
t wt-commit none "$wt" "git commit -m x"
t wt-add none "$wt" "git add CLAUDE.md"
t wt-pnpm none "$wt" "pnpm install"
t wt-redirect none "$wt" "echo hi > build/log.txt"
# A command too long to parse within the hook's timeout asks, even in a worktree; heredoc bodies don't count.
long=$(printf 'git status --short 2>&1; %.0s' $(seq 500))
t too-long ask "$wt" "$long"
t long-heredoc none "$wt" "cat <<'EOF'
$(printf 'git status --short\n%.0s' $(seq 1000))EOF"
# Over 100000 characters, heredoc bodies included, it asks before stripping them (strip_heredocs is slow too).
t too-long-heredoc ask "$wt" "cat <<'EOF' 2>&1
$(printf 'git status --short\n%.0s' $(seq 6000))EOF"
t wt-redirect-abs none "$main" "echo hi > $wt/build/log.txt"
t wt-redirect-in-main-cwd none "$main" "echo hi > .claude/worktrees/1-issue/notes.txt"
t cd-wt-make none "$main" "cd $wt && make tidy"
t cd-wt-chain none "$main" "cd $wt && git add CLAUDE.md && git commit -m x"
t cd-wt-semicolon none "$main" "cd $wt; sed -i s/a/b/ CLAUDE.md"
t cd-wt-relative none "$main" "cd .claude/worktrees/1-issue && make tidy"
t git-C-wt-add none "$main" "git -C $wt add CLAUDE.md"
t git-C-wt-commit none "$main" "git -C $wt commit -m x"
t git-C-relative-wt none "$main" "git -C .claude/worktrees/1-issue add CLAUDE.md"
t make-C-wt none "$main" "make -C $wt tidy"
t noprofile-commit none "$np" "git commit -m x"
t noprofile-pnpm none "$np" "pnpm install"
t noprofile-redirect none "$np" "echo hi > notes.txt"
t plain-pnpm none "$plain" "pnpm install"
t plain-commit none "$plain" "git commit -m x"
t nonexistent-cwd none "$fx/missing" "git add x"
t cd-plain none "$main" "cd $plain && pnpm install"
# Read-only and harmless commands in the main checkout: none.
t ro-status none "$main" "git status --short"
t ro-log none "$main" "git log --oneline origin/main..HEAD"
t ro-log-format none "$main" "git log -8 --format='%h %s%n%b' | grep -nE '^[0-9a-f]{7} |#8[0-9]|#9[0-9]'"
t ro-diff none "$main" "git diff --stat HEAD...origin/main | tail -5"
t ro-diff-three none "$main" "git diff origin/main...227-agent-rules; git log -1 --format=%B 227-agent-rules"
t ro-rtk-status none "$main" "rtk git status --short"
t ro-rtk-log none "$main" "rtk git log -1 --oneline && rtk git status --short"
t ro-git-C none "$main" "git -C $main log -1 --oneline"
t ro-git-C-show none "$main" "git -C ../206-makefile-go-tests-dev show --stat HEAD; git -C ../206-makefile-go-tests-dev diff origin/main...HEAD"
t ro-worktree-add none "$main" "git -C $main worktree add -b 5-x .claude/worktrees/5-x origin/main"
t ro-worktree-list none "$main" "git worktree list"
t ro-stderr-head none "$main" "tea issues 177 --comments 2>&1 | head -100"
t ro-tea none "$main" "tea issues 242 2>&1; tea issues 242 --comments 2>&1 | tail -30"
t ro-glab none "$main" "glab issue list --search solicitud -F details 2>&1 | head -20"
t ro-glab-merge none "$main" "glab mr merge 596 --yes 2>&1 | grep -v \"Update available\""
t ro-glab-json none "$main" "glab mr view 597 -F json 2>/dev/null | jq -r '.state, .merge_commit_sha // .sha'"
t ro-devnull none "$main" "ls .git/sequencer 2>/dev/null; ls .git/hooks/pre-commit"
t ro-devnull-both none "$main" "git fetch origin >/dev/null 2>&1"
t ro-dup none "$main" "echo oops >&2"
t ro-grep none "$main" "grep -n 'git commit' README.md"
t ro-quoted-redirect none "$main" "echo 'a > b' && rg \"x > y\" ."
t ro-quoted-writer none "$main" "echo 'make tidy' \"git add\""
t ro-comment none "$main" "ls # make tidy"
t ro-sed-n none "$main" "sed -n 29,36p build/pr.md"
t ro-sed-e none "$main" "sed -e s/a/b/ CLAUDE.md"
t ro-sed-heredoc-body none "$main" $'cat <<\'EOF\'\nsed -i x y\ngit add z\n> file\nEOF\nls'
t ro-redirect-tmp none "$main" "echo hi > /tmp/x.txt"
t ro-redirect-outside none "$main" "echo hi > $plain/x.txt"
t ro-redirect-var none "$main" 'echo hi > "$OUT/x.txt"'
t ro-rg none "$main" "rg -n pnpm ."
t ro-cd none "$main" "cd $main/build && ls"
t ro-uvx-word none "$main" "echo review"
t ro-here-string none "$main" "cat <<<x"
t ro-make-lint none "$main" "make lint"
t ro-make-audit none "$main" "make audit 2>&1 | tail -20"
t ro-git-worktree-add none "$main" "git worktree add x"
t ro-empty none "$main" ""
# The escape hatch.
t escape-hatch none "$main" "git commit -m x" GIT_FLOW_MAIN_WORKTREE=1
t escape-hatch-pnpm none "$main" "corepack use pnpm@12.21.0" GIT_FLOW_MAIN_WORKTREE=1

# A hook that fails mid-way asks: bad JSON, a failing git.
check bad-input ask "$hook" 'git commit {' X=1
check not-an-object ask "$hook" '[1,2' X=1
check git-fails ask "$hook" "$(jq -c --arg d "$main" '.cwd = $d | .tool_input.command = "git commit -m x"' "$template")" PATH="$fx/stubbin:$PATH"
check no-cwd ask "$hook" "$(jq -c '.cwd = "" | .tool_input.command = "git commit -m x"' "$template")" X=1
# With git failing, a command that writes nothing still passes (the hook runs git only for a writer).
check git-fails-readonly none "$hook" "$(jq -c --arg d "$main" '.cwd = $d | .tool_input.command = "git status"' "$template")" PATH="$fx/stubbin:$PATH"

# The Edit/Write guard on the shared detection: deny in the main checkout, none in a worktree or without a profile.
e() { # e <name> <deny|none> <file>
    check "$1" "$2" "$edit_hook" "$(jq -nc --arg f "$3" --arg d "$main" '{tool_name: "Edit", cwd: $d, tool_input: {file_path: $f}}')" X=1
}
e edit-main deny "$main/CLAUDE.md"
e edit-main-new-dir deny "$main/new/dir/file.md"
e edit-worktree none "$wt/CLAUDE.md"
e edit-noprofile none "$np/CLAUDE.md"
e edit-plain none "$plain/file.md"
e edit-outside none "/tmp/main-worktree-bash-guard-nothing.md"
check edit-escape none "$edit_hook" "$(jq -nc --arg f "$main/CLAUDE.md" '{tool_input: {file_path: $f}}')" GIT_FLOW_MAIN_WORKTREE=1
out=$(jq -nc --arg f "$main/CLAUDE.md" '{tool_input: {file_path: $f}}' | bash "$edit_hook")
if grep -q 'worktree add -b <issue>-<slug> .claude/worktrees/<issue>-<slug> origin/main' <<<"$out"; then
    echo "ok   edit-deny-message"
else
    echo "FAIL edit-deny-message: $out" >&2
    fail=1
fi

[ $fail -eq 0 ] || exit 1
