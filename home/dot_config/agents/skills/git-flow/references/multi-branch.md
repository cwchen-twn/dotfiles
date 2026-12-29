# Multi-branch flow (profile `maintenance-branch:` or a `default-branch:` other than `main`)

Moved from §5 of SKILL.md.

For a repo with a long-lived hotfix branch next to its default branch, where tags may deploy. The repo's release skill
(profile `tags: <path>`) names its tag kinds, versioning and conflict policy; this section is the flow around them.

- **Target choice.** A fix the deployed version needs now targets the maintenance branch; everything else targets the
  default branch. The worktree is based on `origin/<target>` (§1) and its PR/MR targets the same branch: give
  `devflow start` and `devflow ready` the same `--target default|maintenance` (required in such a repo).
- **No pipeline on the maintenance branch.** A repo may run MR pipelines only for MRs into the default branch. An MR
  into the maintenance branch then takes the `no-ci` path (agent-merge.md, "Watch CI"): the profile's gate must have run
  locally, and `## Testing done` names it.
- **Merge-back** (`merge-back: mr`). Fixes on the maintenance branch return to the default branch by MR, from a merge
  branch. An MR straight from the maintenance branch would make an ff-only project rebase it, and that branch carries
  release tags, so the rebase would rewrite tagged history. On GitLab `devflow merge` refuses it.
  1. `devflow start <issue> merge-back --target default`, then `git merge --no-ff origin/<maintenance>` there.
     The tip is the merge commit, so the default branch fast-forwards to it.
  2. Resolve conflicts by the repo's release skill. The gate runs on the result.
  3. `devflow ready <issue> --body-file pr.md --target default` pushes it and opens the MR. It is `Merge: ask` whenever
     the agent resolved code conflicts.
  4. **Never rebase it** (`devflow merge` won't): that flattens the merge. If the default branch moved, build a new
     merge-back branch (new name, e.g. `<issue>-merge-back-2`: reusing the name would need a force-push, which asks).
- **Tags and deploys.** A deploy by pipeline trigger (a variable naming the tag, say) is always the user's (tier 4).
  The agent pushes only `tags-unasked` tag kinds (a snapshot tag that deploys staging, say), and only once the user
  asked for that check (`AGENT_TAG_PUSH=<tag>`). Every other tag waits for the user (§4).
- **Permission rules in the repo.** The global rules have no push allow rules: renovate-config protects the default
  branch and the profile's `maintenance-branch:` on Gitea (push and force-push refused; its CLAUDE.md, "Branch
  protection"), and GitLab default branches refuse force-push. An agent's tag push, however spelled and also inside a
  make target the repo allows, is refused by the global pre-push hook unless `AGENT_TAG_PUSH` names the tag
  (personal-forge.md, "Branch protection"), so a repo needs no push rules of its own; one on a forge that does not
  protect its long-lived branches has no guard for them. Set it on the command (`AGENT_TAG_PUSH=<tag> make …`), only
  once the user asked.
