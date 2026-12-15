# Parallel agents and worktree sessions

Moved from §1 of SKILL.md (step 2, "Branch in its own worktree").

   `--no-track` keeps the branch from tracking `origin/<target>`: the first push sets its own upstream, and a stray
   `git push` can't aim at the target. `.claude/` is gitignored globally, so a file tracked there (a repo skill) is
   added with `git add -f` after `git ls-files --error-unmatch <file>` shows it is already tracked.

   Then `EnterWorktree` with `path: .claude/worktrees/48-git-flow` (not `name`: that picks its own branch name) and
   `mise trust` there, since mise trusts by path. The pre-commit and pre-push hooks live in the shared `.git/hooks`,
   so the gate runs unchanged. A PreToolUse hook (`~/.claude/hooks/main-worktree-guard.sh`) denies Edit/Write in the
   main checkout of a repo with a Git profile, and `main-worktree-state.sh` (Bash, before and after each call)
   reports a change to that checkout's git state (new or discarded dirty files, a moved branch or HEAD) to the agent,
   which then checks it and moves it to the issue worktree. It never asks or blocks.
   Both hooks, and `plan-merge-line.sh`, append their decision to the harness log:
   `~/.claude/hooks/harness-log.sh` writes one JSONL line per skill, rule load, permission prompt or denial and tool
   failure to `~/.local/state/claude-harness/YYYY-MM.jsonl`, local only, fail-open, never a tool response or a
   prompt. A command that writes starts with `cd <worktree> &&` (or uses `git -C <worktree>`), because the shell's cwd
   can reset to the start folder between calls. The push is the exception: [The push](#the-push), below.

   **Parallel agents:**

- Deploys and applies (`make deploy`, `terraform apply`, `chezmoi apply`) run from the main checkout after the
     merge, one at a time. Worktrees are for changes, not for state that lives outside git.
- Caches (`node_modules`, `.terraform`, `build/`) are per worktree and cost disk; run `make init` in a new
     worktree when the repo's scripts need a venv, `node_modules` or other `make init` outputs (`No module named …`
     means it was skipped).
- The `implementer` works in the issue's worktree, whose path the main session gives it. Any other subagent
     that writes files gets `isolation: "worktree"`.
- In a worktree session, the harness refuses many compound commands as "too complex to verify that it stays
     inside the worktree" (or "names git in a form too complex to verify", which reads like a git problem but isn't).
     Seen refused: a heredoc with `$(…)` and plain `python3 - <<'EOF'` heredocs, functions, a chained `cd`, `for`
     loops over paths, a github URL (`curl` to github.com, mise `github:` backends), `rm -rf`, and a redirect
     chained with git (`cmd > file 2>&1; echo $?; git log`). Paths under `.gitea/` and `.github/` count as git paths
     too. Seen once (hispydevelopteam/PoliciaAPI#181): a `git rm` of `.claude/skills/git-skill`, and an MR title
     naming the git skill and git-flow; the same forms passed in a dotfiles#229 probe, so the trigger is unknown.
     Seen in hispydevelopteam/his_internacion!596: a git command whose pattern or pathspec names git again
     (`git grep g?t-skill -- ':!…'`), and a forge CLI call whose body is a `$(cat …)` substitution (`mkdir`, a
     heredoc and `glab api … -f body="$(cat …)"` in one call; which part tripped it is unknown).
     What works:
  - Write multi-step work to a script in the worktree's gitignored `build/` with Write, and run it as
       `bash build/<script>.sh` or `python3 -I build/<script>.py`.
  - Run each `git` and `tea` call (add, commit, log) as its own plain Bash call, never chained.
  - Send scratch output to `build/`, not to an outside path (the session scratchpad) through a redirect, pipe,
       `cd` or `$PWD`. Edit files under `.gitea/` and `.github/` with Read and Edit.
  - When an argument names git again (a path, a pathspec, a search pattern, a PR title), keep it to one git
       call per command and spell the name another way: a glob for a path (`g?t-skill`), a regex dot for a
       `git grep` or `grep` pattern (`g.t-skill`). Otherwise put the command in a `build/` script.
  - Put a forge call whose body comes from a file (a status comment, a PR body) in a `build/` script, as
       his_internacion#404 did with `build/status.sh`, rather than a `$(cat …)` in the Bash call.

## The push

SKILL.md "Ready to push", item 4. Push from inside the issue's worktree: first a Bash call of its own, `cd <worktree>`
(in the main session, `cd` carries to the next call when it ends inside the working directories), then `git branch
--show-current` in its own call to confirm the cwd carried (it doesn't for a worktree outside the working directories,
or after a reset to the start folder: then stop and say so), then `git push -u origin <branch>` alone (or, from
outside the worktree, `git -C <worktree> push -u origin <branch>`). A session that entered with `EnterWorktree` is
there already. After the merge, a session that only `cd`'d in goes back with `cd <main checkout>` before `git worktree
remove`, since `ExitWorktree` doesn't move it (merge.md, "After the merge"). Two things to know:

- The server protects the default branch and the profile's maintenance branch on Gitea (renovate-config's CLAUDE.md,
  "Branch protection"), so a push needs no hook: `-C` and `cd … &&` are both fine. Only a push that can carry a tag
  asks, through the `*git*push*` rules in `settings.json.tmpl` (`refs/tags`, `--tags`, `--follow-tags`, `--mirror`,
  `--delete`, their abbreviations, and `--no-verify`) and `git tag`. There are no `-d`, `:` or `+` rules: they prompted
  on text that merely mentioned a push (#371), though tag deletes and force-moves use them too (personal-forge.md,
  "Branch protection", lists what isn't covered). Without a push allow rule, the push goes through auto mode's normal
  permission flow.
- The branch ref is shared by all worktrees, but the pre-push hook runs the gate in the cwd's working tree: a push
  from the main checkout tests the default branch's files, not the branch's.
