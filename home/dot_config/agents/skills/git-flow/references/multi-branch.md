# Multi-branch flow (profile `maintenance-branch:` or a `default-branch:` other than `main`)

Moved from §5 of SKILL.md.

For a repo with a long-lived hotfix branch next to its default branch, where tags may deploy. The repo's release skill
(profile `tags: <path>`) names its tag kinds, versioning and conflict policy; this section is the flow around them.

- **Target choice.** A fix the deployed version needs now targets the maintenance branch; everything else targets the
  default branch. The worktree is based on `origin/<target>` (§1) and its PR/MR targets the same branch.
- **No pipeline on the maintenance branch.** A repo may run MR pipelines only for MRs into the default branch. An MR
  into the maintenance branch then takes the `no-ci` path (agent-merge.md, "Watch CI"): the profile's gate must have run
  locally, and `## Testing done` names it.
- **Merge-back** (`merge-back: mr`). Fixes on the maintenance branch return to the default branch by MR, from a merge
  branch. An MR straight from the maintenance branch would make an ff-only project rebase it, and that branch carries
  release tags, so the rebase would rewrite tagged history.
  1. `<issue>-merge-back` from `origin/<default>` in its own worktree, then `git merge --no-ff origin/<maintenance>`.
     The tip is the merge commit, so the default branch fast-forwards to it.
  2. Resolve conflicts by the repo's release skill. The gate runs on the result.
  3. Push the branch and open the MR into the default branch. It is `Merge: ask` whenever the agent resolved code
     conflicts.
  4. **Never `--rebase` it:** that flattens the merge. If the default branch moved, build a new merge-back branch
     (new name, e.g. `<issue>-merge-back-2`: reusing the name would need a force-push, which asks).
- **Tags and deploys.** A deploy by pipeline trigger (a variable naming the tag, say) is always the user's (tier 4).
  The agent pushes only `tags-unasked` tag kinds (a snapshot tag that deploys staging, say), and only once the user
  asked for that check. Every other tag waits for the user (§4).
- **Permission rules in the repo.** The global allow rule `git push origin *` matches a single tag or a non-`main`
  long-lived branch, and the global ask rules name only `main`/`master`. The `push-guard` PreToolUse hook
  (`~/.claude/hooks/push-guard.sh`) closes that in every repo with an allowlist: only the "Ready to push" form,
  `git push [-u] origin <branch>` alone in its Bash call, runs unasked, and only when `<branch>` is not a tag, `main`,
  `master`, or the profile's `default-branch:` or `maintenance-branch:` (origin/HEAD's branch with no profile). Every
  other `git push` asks. So a repo needs no push ask rules of its own. The `tags-unasked` kinds go through a make
  target the repo allows: its script pushes the tag inside `make`, where the hook doesn't look, and a raw
  `git push origin <tag>` still asks.
