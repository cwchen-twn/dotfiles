# Merge fallbacks, stacked PRs, Renovate PRs

Moved from §3 of SKILL.md.

  `devflow merge <pr>` does both of these on Gitea and GitLab: when the target moved it rebases on the server (never a
  merge-back PR (§5): build a new merge-back branch instead; a conflict there stops it and is reported), and after the
  merge it pulls, checks `git cherry origin/<target> <branch>` and only then removes the worktree and branch (a `+` line
  stops it). Gitea rebases and merges in one call (`"Do":"rebase"`). GitLab's rebase is a step of its own: the command
  ends in `rebased`, exit 10, and the new head needs `devflow ci-wait <pr>` and `devflow merge <pr>` again.

  GitHub has no server-side fallback here: a local `git rebase origin/<target>` and `git push --force-with-lease` of
  the branch run only when the user asks. After a GitHub merge: `ExitWorktree` with `action: keep`,
  `git pull --ff-only`, `git cherry origin/<target> <branch>` (all `-`: a server rebase gives new hashes, so
  `merge-base --is-ancestor` lies), then `git worktree remove` and `git branch -D <branch>`.
  The removal deletes gitignored files (a `.env`) without a word: read `git status --short --ignored` there first.

- When the merged PR ends a stage (its OpenSpec change archived), the **handoff** skill files the next proposal's issue
  and launches its session.

**Cleaning up without a merge** (Gitea and GitLab). `devflow clean <issue>` removes one issue's worktree and branch;
`devflow clean --list` shows them all. It keeps unsaved work unless `--discard`: ask the user first.

`devflow clean --prune` does it for every issue branch. It is a preview until `--yes`, which an agent passes only when
the user asked.

- Removed: branches of merged PRs. `--abandoned` adds PRs closed unmerged, and branches with no PR whose issue is
  closed. `--remote` deletes `origin/<branch>` too.
- A branch that is not at its merged or closed PR's head (the name used again, or commits added since) goes only when
  its issue is closed.
- Kept, with the reason: an open PR; no PR and an open issue (another session may be working there); anything that
  would lose work; the branch in the main checkout; a detached or locked worktree; the one the command runs from.
- Exit 1 means a check or removal failed: read its `failed` line, or a `removed` line that says what was not done.

**Stacked PRs** (work that splits into dependent changes):

- Branch each one from the previous branch's tip, not from the target, in its own worktree
  (`git worktree add -b <next> .claude/worktrees/<next> <previous-branch>`). Every PR still targets the target
  branch; its body says `Stacked on #<n>, merge after it`.
- Merge in order. Each fast-forwards when the previous one did; if the previous one took the server rebase, the next
  one takes it too.

**Never rewrite pushed history to fix a branch.** Add a follow-up commit; it must still stand on its own.

**Renovate PRs/MRs** (`renovate/*` branches, opened by the bot):

- No issue needed; the Dependency Dashboard tracks them.
- Review, merge, and deploy the way the repo deploys.
- Don't push to a Renovate branch unless you need to: Renovate stops rebasing a branch once a human commits to it.
