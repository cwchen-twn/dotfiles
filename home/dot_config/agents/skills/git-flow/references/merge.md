# After the merge, stacked PRs, Renovate PRs

Moved from §3 of SKILL.md.

  1. **The target moved** (Gitea answers 405 or 409): **don't rebase locally and don't force-push.** Merge with
     `"Do":"rebase"`: Gitea rebases the branch onto the target on the server and fast-forwards. History stays linear;
     only the committer is rewritten. Never on a merge-back PR (§5): build a new merge-back branch instead.
  2. **The server rebase conflicts:** stop and report. Never resolve it with a force-push.

  On GitLab the same fallback is `glab mr merge <n> --rebase --yes` (forges.md), with the same merge-back exception.
  GitHub has no server-side fallback here: a local `git rebase origin/<target>` and `git push --force-with-lease` of
  the branch run only when the user asks.

- After the merge: `ExitWorktree` with `action: keep` (back to the main checkout; in a session that started inside
  the worktree it is a no-op, so prefix each command with `git -C <main checkout>`; a session that only cd'd into
  the worktree to push, as in [worktrees.md, "The push"](worktrees.md#the-push), runs `cd <main checkout>` first, or
  `git worktree remove` deletes its cwd), then
  `git pull --ff-only`, then check the branch is on the target: `git cherry origin/<target> <branch>`. A server
  rebase gives its commits new hashes, so `git merge-base --is-ancestor` says "not on the target" although the PR
  merged; `git cherry` compares patches. When every line starts with `-`, run
  `git worktree remove .claude/worktrees/<branch>` and `git branch -D <branch>` (`-D`: `-d` refuses after a
  rebase). A line starting with `+` is a patch that isn't on the target: stop and report.
- When the merged PR ends a stage (its OpenSpec change archived), the **handoff** skill files the next proposal's issue
  and launches its session.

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
