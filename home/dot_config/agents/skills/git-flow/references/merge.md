# Merge fallbacks, stacked PRs, Renovate PRs

Moved from §3 of SKILL.md.

  On Gitea `devflow merge <pr>` does both of these: when the target moved (405 or 409) it retries once with the server
  rebase (`"Do":"rebase"`, never on a merge-back PR (§5): build a new merge-back branch instead; a conflict there stops
  it and is reported), and after the merge it pulls, checks `git cherry origin/<target> <branch>` and only then
  removes the worktree and branch (a `+` line stops it).

  On GitLab the same fallback is `glab mr merge <n> --rebase --yes` (forges.md), with the same merge-back exception.
  GitHub has no server-side fallback here: a local `git rebase origin/<target>` and `git push --force-with-lease` of
  the branch run only when the user asks. After a GitLab or GitHub merge: `ExitWorktree` with `action: keep`,
  `git pull --ff-only`, `git cherry origin/<target> <branch>` (all `-`: a server rebase gives new hashes, so
  `merge-base --is-ancestor` lies), then `git worktree remove` and `git branch -D <branch>`.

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
