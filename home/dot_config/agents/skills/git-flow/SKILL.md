---
name: git-flow
description: Git workflow for every repository, on any forge (Gitea, GitLab, GitHub): issue → branch → draft PR/MR → fast-forward merge before development starts, commit messages, release tags, per-repo overrides from a "Git profile". Use before any code or config change; when creating an issue, branch, PR or MR; when committing; and when merging, tagging or releasing. A repo's own git or commit skill takes precedence for what it covers.
---

# Git flow

**Order of precedence:** the repo's own git or commit skill (e.g. `.claude/skills/commit-style`), for what it covers;
then the repo's **Git profile** (below); then these defaults.

**Ready to push.** Commit, push the issue branch and open its **draft** PR/MR without asking, once all of these hold:

1. `make lint` passed on every commit (pre-commit hook), and the gate passes on the push (pre-push hook).
2. The reviews the change needs found no blockers: `/code-review medium` on the diff (`high` if risky, never `low`);
   `infra-reviewer` for infra or CI; `/security-review` when auth, input handling, secrets or crypto changed. Every
   finding is fixed, or listed in the PR body. Give `/code-review` the three-dot range from the target branch
   (`origin/<target>...<branch>`), and check which diff it reviewed before an empty result counts.
   Levels, ranges: [references/review-range.md](references/review-range.md).
3. The branch is the issue's branch, never the default or maintenance one, and the push names it:
   `git push -u origin <branch>`. The server refuses pushes to those branches (renovate-config, "Branch
   protection"), and a push that can carry a tag asks (settings rules). The first push is plain; after a
   fix-up, force-pushing the issue branch (prefer `--force-with-lease`) is allowed. Nothing stray or secret is
   committed.
4. On Gitea, `devflow ready <issue> --body-file pr.md` pushes and opens the draft PR from any cwd. On GitLab and GitHub
   the push is its own Bash call from the worktree ([why](references/worktrees.md#the-push)).

**OpenSpec archive.** In a repo with `openspec/`, the last commit on the branch archives the change, before the push.
Steps: [references/openspec-archive.md](references/openspec-archive.md).

Then report the PR link. If any condition fails, stop and report instead of pushing.

**Agent-merged PRs.** Merge without asking only when CI passed on the PR's head commit, the "Ready to push" reviews left
nothing open, and the PR is a `docs` PR (never the agents' own config), a `deps-minor` Renovate PR or a `planned` one
(the approved plan said **Merge: agent**, and the PR body carries `Merge: agent (agreed in plan)` from the start), as
far as the profile's `auto-merge:` allows. Every plan that ends in a PR carries a `Merge:` line (AGENTS.md); a missing
line means ask. Start a background `devflow ci-wait <pr>` right after opening the PR (GitLab and GitHub: forges.md), and
say "not watching" when none runs. The class rules and the steps per outcome of the wait are in
[references/agent-merge.md](references/agent-merge.md).

**Ask first:** force-pushing anything but the issue's own branch, any push to `main` (or to the profile's default or
maintenance branch), merging any other PR, tags, `make release … confirm=yes` and deploys. A pushed tag may **deploy**.

## 0. Detect the forge and the profile

Run `git remote get-url origin`: the host says the forge (Gitea → `tea`, GitLab → `glab`, GitHub → `gh`), and a
GitHub repo that is only a push mirror of Gitea is never worked on directly. The host table and the checks are in
[references/forges.md](references/forges.md), "Detect the forge".

Read [references/forges.md](references/forges.md) before the first forge command in a session: it has the commands
per forge.

**Git profile.** Look for a `## Git profile` block in the repo's `CLAUDE.md` or `AGENTS.md`. Every key is optional and
missing keys take a default. The keys and values are in [references/profile.md](references/profile.md).

Below, **`main`** and **the default branch** mean the profile's `default-branch:`, and **the target branch** is the
branch a change is based on and merged into: the default branch, or the maintenance branch (§5). Without
`maintenance-branch:` the target is always the default branch.

## 1. Before any development: issue → branch → draft PR

Every change, config, CI, docs and skills included, goes through an issue and a PR or MR.

- Never commit to the default or maintenance branch, and never start on an unrelated one.
- Never edit in the main checkout: it stays on a clean default branch (the profile's `default-branch:`), so several
  agents can work in one repo at once. Read-only work (questions, reviews, plans) stays there.

1. **Issue.** Search first; create one only if none exists. Use [templates/issue.md](templates/issue.md) and leave out
   any section that would be empty: `## Description`, `## Plan`, `## Details`, `## Challenge`,
   `## Reference` (what each holds: [references/brief.md](references/brief.md)).

   `devflow start` (step 2) puts the issue on its owner's board (the map:
   [personal-forge.md](references/personal-forge.md); GitHub: forges.md). Only the issue goes on the board; its PR is
   linked by `Closes #N`, and Renovate PRs stay off (§3).

   **The issue body is the brief.** Once the user approves a plan, it goes into `## Plan` as written, and the
   `implementer` gets the same text. Check the risky step (a tool pin, a prescribed command line, a CI install) before
   the hand-off: [references/brief.md](references/brief.md).

2. **Branch in its own worktree.** One issue = one branch = one worktree = one PR. Name it `<issue>-<short-slug>`,
   create it from the remote target branch under `.claude/worktrees/`, and move the
   session into it:

   On Gitea, `devflow start <issue> <slug>` does it (board, worktree, `mise trust`, status comment) and prints the
   worktree's path: then `EnterWorktree` with `path:` set to it (not `name`). GitLab and GitHub, the hooks, parallel
   agents and the harness's refusals in a worktree session: [references/worktrees.md](references/worktrees.md).

   **Status comment.** One comment on the issue, edited in place at each milestone (worktree created, implementer done,
   review, PR opened, CI, merged), holding the criteria checklist and a dated log.
   On Gitea `devflow status <issue> [--check N]… <line>` (`start`, `ready` and `merge` write their own
   entries); elsewhere forges.md.

3. **Draft PR/MR.** Push and open it once the work is "ready to push" (top of this skill); it stays a draft until the
   user marks it ready, or until it is an agent-merged PR whose CI passed.
   - **Title:** the conventional subject of the main change (§2). **Body:** [templates/pr.md](templates/pr.md), whose
     sections ([references/pr-body.md](references/pr-body.md)) are `Closes #<issue>`, What, Testing done, Lessons
     (proposed, not applied: the user picks, below), Before merge / deploy, and the attribution line.
   - On a change of direction, update the body (`devflow body`). It describes what merges.

   **Pick the lessons.** When you report the opened PR and its `## Lessons` isn't "none", ask the user which to keep
   in one AskUserQuestion call: `multiSelect` questions listing the lessons, each with where the rule would go (up to
   4 options per question and 4 questions per call; with more lessons, group related ones into one option).
   `devflow lessons <pr>` prints the items as JSON for it (Gitea). Where a lesson goes, by the first line that fits:
   [references/lesson-placement.md](references/lesson-placement.md).
   Before filing against a file with a size budget, check its slack, and cite a commit by its hash on the target
   branch ([references/brief.md](references/brief.md), "A lesson filed against a budgeted file").

   Offer only what clears the bar in lesson-placement.md. Then:
   - append each picked lesson to the open `harness lessons YYYY-MM` issue in the repo that owns the rule (dotfiles
     for AGENTS.md, rules, skills, agents and hooks; project-template for template files), creating it when none is
     open, linking the PR. One PR lands them at the monthly harness review. Filing is tier 2: nothing changes until
     that PR merges;
   - record what was filed under `## Lessons` with `devflow lessons <pr> --filed <owner>/<repo>#<n>…` (it adds the
     `Filed:` line; by hand elsewhere). Skipped lessons stay in the body as the record.

## 2. Commits

Pick the style from the profile. Both styles are described in
[references/commit-styles.md](references/commit-styles.md).

- **`reasoned-list` (default):**
  - a past-tense, sentence-case subject that names the intention;
  - a 1–3 sentence reason, then a numbered change list;
  - `Closes #N` or `Refs #N`.
- **`finding-prose`:** the subject states the finding; the body is prose with measurements.

Rules for every style:

- Conventional type: `feat` `fix` `perf` `refactor` `chore` (and `docs`, where the repo uses it).
- **No scope.** `chore(deps):` is Renovate's only.
- No trailing period. Exactly one type.
- **Run `make lint` before committing, and the gate** (profile `gate:`, default `make audit`) **before pushing.**
  - Hook details (`mise exec`, the long timeout, `git log -1`, a refused hook, folding a fix into an unpushed commit):
    [references/commit-rules.md](references/commit-rules.md).
- Each commit must stand on its own: with fast-forward merges, `main` gets the branch's commits as they are.
- End with the Co-Authored-By line the session asks for.

## 3. Merge

- **`fast-forward-only` (default):** no merge commit, no squash. Merge through the forge, never by pushing `main`
  (the forms are in `forges.md`; **`tea pulls merge`'s default style creates a merge commit**, so don't use it bare).
  On Gitea that is `devflow merge <pr>`, which rebases on the server when the target moved;
  never rebase locally or force-push. [references/merge.md](references/merge.md) has the GitLab and GitHub forms.
- After the merge: `ExitWorktree` with `action: keep` first when the session is inside the worktree. `devflow merge`
  then pulls, checks `git cherry origin/<target> <branch>` and removes the worktree and branch (a `+` line stops it).
  GitLab and GitHub by hand, stacked PRs and Renovate PRs: [references/merge.md](references/merge.md).
- No merge (PR closed unmerged, or none): `devflow clean <issue>` (`--list` finds them), which keeps
  unsaved work unless `--discard`: ask the user first.
- A merged PR that ends a stage goes on to the **handoff** skill.

**Prefer a follow-up commit to rewriting pushed history;** it must still stand on its own. A `--force-with-lease`
rewrite of the issue's own branch is allowed before review.

## 4. Release and deliver (profile `tags:` ≠ `none`)

See [references/release-tags.md](references/release-tags.md) for tagging and release pages, and
[references/delivery.md](references/delivery.md) for images and the hand-off to an infra repo. The non-negotiables:

- Tag with `make release version=X.Y.Z summary="…"` where the repo has it (makefile skill). It previews the message;
  `confirm=yes` tags and pushes. It only makes the tag: **CI publishes**, the image (profile `image:`) and the
  release page (profile `release:`).
- Tags are always annotated (`git tag -a`), and the message lists the changes since the previous tag of the same series.
- Production or release tags go only on commits that are on the default branch (or, for a hotfix release, the
  maintenance branch), and whose CI run passed.
- **Never move, delete or re-push an existing tag.** Fix forward with the next version.
- After pushing, watch every run the tag started and report the **result**: image tags, release page URL, the bump
  PR in the infra repo. Not just that the tag was pushed.

What the agent does unasked, and what waits for the user: the table in [references/delivery.md](references/delivery.md).

## 5. Multi-branch flow (profile `maintenance-branch:` or a `default-branch:` other than `main`)

For a repo with a long-lived hotfix branch next to its default branch, where tags may deploy: target choice,
merge-back MRs, and tags and deploys. Read [references/multi-branch.md](references/multi-branch.md).
