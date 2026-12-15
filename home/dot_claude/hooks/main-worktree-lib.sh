# shellcheck shell=bash
# Sourced by the main-worktree hooks (main-worktree-guard.sh for Edit/Write, main-worktree-state.sh for Bash).
# Not executable and not a hook itself. Both hooks find it through the directory of their own script.

# mwl_main_top <dir>: print the toplevel of <dir>'s repo when <dir> is in the main worktree of a repo that follows
# git-flow (its CLAUDE.md or AGENTS.md has a `## Git profile`). Returns 0 then; 1 when not applicable (not in a repo,
# a linked worktree, no profile: a normal pass); 2 when git fails in a way that isn't "not a repo".
mwl_main_top() {
    local dir=$1 top git_dir common_dir
    top=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null) || return 1
    # A linked worktree has its own git dir; only the main one shares it with the common dir.
    git_dir=$(git -C "$dir" rev-parse --path-format=absolute --git-dir) || return 2
    common_dir=$(git -C "$dir" rev-parse --path-format=absolute --git-common-dir) || return 2
    [[ $git_dir == "$common_dir" ]] || return 1
    grep -qs '^## Git profile' "$top/CLAUDE.md" "$top/AGENTS.md" || return 1
    printf '%s\n' "$top"
}

# mwl_default_ref <top>: print the repo's own default branch as origin/<name>: the profile's `default-branch:`, else
# origin/HEAD, else origin/main, so a hook still has a name when both lookups fail. The name lands in a command the
# agent is told to run, and origin/HEAD comes from the remote: allow only plain ref characters (git allows ; $ ` & in
# ref names).
mwl_default_ref() {
    local top=$1 default
    # (sed exits 2 when one of the two files is missing, after printing the other's match: don't let that clear it.)
    default=$({ sed -n 's/^default-branch:[[:space:]]*\([^[:space:]#]*\).*/origin\/\1/p' "$top/CLAUDE.md" \
        "$top/AGENTS.md" 2>/dev/null || true; } | head -n1)
    [[ -n $default ]] || default=$(git -C "$top" symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null) || default=
    [[ $default =~ ^origin/[A-Za-z0-9._/-]+$ ]] || default=origin/main
    printf '%s\n' "$default"
}

# mwl_repo_main_top <dir>: print the main checkout's toplevel of the repo <dir> is in, whether <dir> is in the main
# checkout or in a linked worktree of it (found through --git-common-dir), when that repo has a `## Git profile`.
# Returns 0 then; 1 when not applicable (not in a repo, no profile, a git dir that isn't <top>/.git).
mwl_repo_main_top() {
    local dir=$1 common top
    common=$(git -C "$dir" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || return 1
    [[ $common == */.git ]] || return 1
    top=${common%/.git}
    grep -qs '^## Git profile' "$top/CLAUDE.md" "$top/AGENTS.md" || return 1
    printf '%s\n' "$top"
}
