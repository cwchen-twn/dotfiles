#!/bin/bash
# claude-next finds a checkout by its origin URL and names the CLI of the origin's forge. Fixture checkouts (Gitea,
# GitLab with a nested group and a directory name that differs from the project, GitHub, a duplicate project name) are
# built under build/claude-next-fixture, and the script runs outside tmux, where it prints the command. Every case
# asserts the exit status and a fragment of the output: a case whose output is empty or whose status is wrong fails.
#   scripts/check-claude-next.sh [path to claude-next]
set -euo pipefail

# A git hook exports GIT_DIR and friends, which would send the fixtures' git calls to the real repository.
while IFS= read -r v; do unset "$v"; done < <(compgen -e | grep '^GIT_' || true)

script=${1:-home/dot_local/bin/executable_claude-next}
[ -x "$script" ] || {
    echo "check-claude-next: $script is not an executable file" >&2
    exit 1
}
script=$(cd "$(dirname "$script")" && pwd)/$(basename "$script")

fx=$PWD/build/claude-next-fixture
rm -rf "$fx"
mkdir -p "$fx"

mk() { # mk <relative dir> <origin url>
    mkdir -p "$fx/$1"
    git -C "$fx/$1" init -q
    git -C "$fx/$1" remote add origin "$2"
}
mk gitea/cwchen-twn/dotfiles "https://git.example.org/cwchen-twn/dotfiles.git"
mk gitlab/acme/hisag "git@gitlab.example.com:acme/sub/PoliciaAPI.git"
mk gitlab/acme/ssh-port "ssh://git@gitlab.example.com:2222/acme/portproject.git"
mk gitlab/acme/selfhosted "git@git.example.gov:acme/selfhosted.git"
mk gitlab/acme/gh-clone "git@github.com:someone/ghproject.git"
mk gitlab/acme/dup-a "https://gitlab.example.com/acme/twin"
mk gitlab/other/dup-b "https://gitlab.example.com/other/twin.git"
# A skill whose name contains "git" is named in the prompt, and a worktree is not a checkout.
mkdir -p "$fx/gitlab/acme/hisag/.claude/skills/git-skill"
: >"$fx/gitlab/acme/hisag/.claude/skills/git-skill/SKILL.md"
mkdir -p "$fx/gitea/cwchen-twn/dotfiles/.claude/worktrees/1-x"
git -C "$fx/gitea/cwchen-twn/dotfiles/.claude/worktrees/1-x" init -q
git -C "$fx/gitea/cwchen-twn/dotfiles/.claude/worktrees/1-x" remote add origin "https://git.example.org/cwchen-twn/dotfiles.git"

fail=0
# t <name> <expected status> <expected output fragment> <args...>
t() {
    local name=$1 want=$2 frag=$3 out rc=0
    shift 3
    out=$(env -u TMUX CLAUDE_NEXT_ROOT="$fx/gitea:$fx/gitlab" "$script" "$@" 2>&1) || rc=$?
    out=${out//\\/} # printf %q escapes the spaces of the prompt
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

t gitea-full 0 "cd $fx/gitea/cwchen-twn/dotfiles && " cwchen-twn/dotfiles 5
t gitea-cli 0 "tea issues 5" cwchen-twn/dotfiles 5
t gitea-no-skill 0 "Follow git-flow and stop" dotfiles 5
t gitlab-nested-full 0 "$fx/gitlab/acme/hisag" acme/sub/PoliciaAPI 178
t gitlab-cli 0 "glab issue view 178" acme/sub/PoliciaAPI 178
t gitlab-bare-project 0 "$fx/gitlab/acme/hisag" PoliciaAPI 178
t gitlab-bare-dir 0 "$fx/gitlab/acme/hisag" hisag 178
t gitlab-skill 0 ".claude/skills/git-skill" PoliciaAPI 178
t gitlab-ssh-port 0 "glab issue view 3" acme/portproject 3
t gitlab-selfhosted-by-tree 0 "glab issue view 4" acme/selfhosted 4
t github-cli 0 "gh issue view 7" someone/ghproject 7
t path-arg 0 "glab issue view 9" "$fx/gitlab/acme/hisag" 9
t ambiguous 1 "ambiguous" twin 1
t full-path-not-ambiguous 0 "$fx/gitlab/other/dup-b" other/twin 1
t missing 1 "no checkout of nope/none under" nope/none 1
t bad-issue 1 "issue must be a number" dotfiles x
t bad-usage 1 "claude-next <owner/repo" dotfiles
t help 0 "claude-next <owner/repo" --help

# The worktree's origin must not make dotfiles ambiguous: gitea-full above already succeeded with one match.
if [ $fail -ne 0 ]; then
    exit 1
fi
