---
name: git-flow
description: Git workflow for every repository, on any forge (Gitea via tea, GitLab via glab, GitHub via gh). It covers the issue → branch → draft PR/MR → fast-forward merge flow that must exist before development starts, commit messages, annotated release/deploy tags, and what a tag sets off (CI release pages, images, the Renovate hand-off to an infra repo), with per-repo overrides from a "Git profile" block. Use before starting any code or config change; when creating an issue, branch, PR or MR; when committing or writing a commit message; and when merging, tagging, releasing or publishing an image. A repo-specific git or commit skill, if present, takes precedence for whatever it covers.
---

# Git flow

**Order of precedence:**

1. the repo's own git or commit skill (e.g. `.claude/skills/commit-style`), for what it covers;
2. the repo's **Git profile** (below);
3. these defaults.

**Ready to push.** Commit, push the issue branch and open its **draft** PR/MR without asking, once all of these hold:

1. `make lint` passed on every commit (pre-commit hook), and the gate passes on the push (pre-push hook).
2. The reviews the change needs found no blockers: `/code-review` on the diff; `infra-reviewer` for infra or CI;
   `/security-review` when auth, input handling, secrets or crypto changed. Every finding is fixed, or listed in the
   PR body. Give `/code-review` its target explicitly: the branch's own changes, as the three-dot range from the
   target branch (`origin/<target>...<branch>`, the changes since the merge base), not the two-dot one
   (`origin/<target>..<branch>`), which shows every commit the target gained since as reverted. In a stacked
   worktree, give the range from the base branch's tip. Check in its output which diff it reviewed before counting
   an empty result as "no blockers": a review of the wrong target also comes back empty.
3. The branch is the issue's branch, never the default or maintenance one, and the push names it:
   `git push -u origin <branch>`, not `HEAD` or `@` (those prompt). It is a plain push (no `--force*`), and nothing
   stray or secret is committed.
4. The push is **its own Bash call**, with nothing chained before or after it. Commit, push and open the PR as
   separate calls. The permission rules match the whole command string, so a trailing `; git switch main`, or a
   `+`, `HEAD` or `-d` in a commit message or JSON body, makes a branch push prompt as a push to `main`.

**OpenSpec archive.** In a repo with `openspec/`, the last commit on the branch archives the change
(`/openspec-archive-change <change>` or `openspec archive <change> -y`), before the push and the draft PR. Run
`make tidy` then `make lint` after the archive and before the commit: it writes `## Purpose` without the blank line
markdownlint (MD022) wants. The archive and its spec updates then land in the same PR as the code, and nothing needs a
commit on `main`. After that commit, `openspec/changes/archive/` is the frozen record: never edit it.

- A review fix that changes the behaviour updates `openspec/specs/`.
- A design decision that changed is noted in the PR body, or in the repo's CLAUDE.md when it outlives the PR. The
  archived `design.md` keeps the original text.
- A brief for such a fix names that target (`openspec/specs/<capability>/spec.md`, the PR body), never a file of the
  archived change (cwchen-twn/catopia-disk#7).

Before the merge, `openspec list` shows no active change for this work.

Then report the PR link. If any condition fails, stop and report instead of pushing.

**Agent-merged PRs.** Merge without asking when all of these hold:

- The PR is in one of these classes, and the profile's `auto-merge:` doesn't leave its class out:
  - `docs`: the diff touches only Markdown, `docs/` or comments. No code, config or CI, and none of the agents'
    own rules (`.claude/`, `CLAUDE.md`, `AGENTS.md`, skills, agents, hooks): AGENTS.md makes those `Merge: ask`,
    even when the diff is Markdown only (hispydevelopteam/PoliciaAPI!308).
  - `deps-minor`: a Renovate PR (`renovate/*`) whose updates are all patch or minor. Never a major.
  - `planned`: the plan the user approved said **Merge: agent**, and the PR body carries the line
    `Merge: agent (agreed in plan)` from the moment the PR is opened. **Every plan that ends in a PR carries a
    `Merge:` line**, whatever the task, with its reason in parentheses. `agent` is the default, and `ask` is only
    for the cases AGENTS.md lists (CI or deploys, infra, secrets, auth, the agents' own rules, permissions or hooks,
    unrecoverable deletes, or the user should see it working first). Decide it while planning: approving the plan
    is the user's confirmation, and a missing line means ask. A PreToolUse hook on ExitPlanMode
    (`~/.claude/hooks/plan-merge-line.sh`) denies a plan without the line or without a reason. Merge in a Bash
    call of its own, separate from marking the PR ready.
    **Say the decision in chat as well:** the message that presents the plan (and a revised plan after a rejection)
    names it, e.g. "Merge: agent, I merge after CI" or "Merge: ask, you merge". The user approves the chat as much
    as the plan file. The PR report repeats it.
- CI passed on the PR's head commit, and the "Ready to push" reviews left nothing open.

After an auto-mode block, don't retry the same call: add what's missing (the marker line, the ready state) or ask.

**Watch CI.** Right after opening an agent-merged PR, start a background wait on its head commit's CI
(`run_in_background`, the "Wait for CI" row in forges.md). It is a bounded loop that prints the final state and
never chains the merge, and the harness notifies the session when it exits. Start it from the main checkout (or
`cd` to it in the command), never from an issue worktree: removing that worktree after another PR's merge kills the
loop with `getwd: no such file or directory`. Then:

- **success:** in separate Bash calls, check the PR body has its marker (`planned`), mark it ready (Gitea: drop
  `WIP:`), merge it as in §3, clean up, and report the merged commit. On GitLab those steps come first: check the
  marker, `glab mr update <n> --ready`, then `glab mr merge <n> --yes` (auto-merge), and only then start the wait,
  whose `success` means merged: clean up and report.
- **no-ci:** no workflow ran for the head commit (its paths filters skipped a docs-only change). A `docs` or
  `planned` PR merges on the pre-push gate alone, as for success; the report says CI didn't run. Any other class
  waits for the user.
- **failure or timeout:** report the failing job and stop. Don't retry the merge.
- **rebase** (GitLab): the target branch moved under an ff-only project. Run the Rebase+FF row (`glab mr merge <n>
  --rebase --yes`) once, then wait again. A merge-back MR (§5) is the exception: `--rebase` would flatten its merge
  commit, so build a fresh merge-back branch instead.
- **No final word** (killed, or the output ends without one of the recipe's words, whatever the exit code): the
  wait didn't finish. Check the status once by hand (the "CI status" row) and act on it. If it is still pending,
  don't restart the same loop: report "not watching", or schedule a re-check (`ScheduleWakeup` in a `/loop`).
- **Not watching** (the session ends, or the user said to wait): say so in the report ("not watching CI; say
  `merge #N` when it's green"). Never write "I'll merge once CI passes" without a wait running.

Gitea reads a `WIP:` draft as `mergeable: false`: mark it ready, re-check `mergeable`, and if it is still false check
whether the target branch moved (§3).

**Ask first:** force-push (even `--force-with-lease`), any push to `main` (or to the profile's default or maintenance
branch), merging any other PR, tags, `make release … confirm=yes` and deploys. A pushed tag may **deploy**.

## 0. Detect the forge and the profile

```bash
git remote get-url origin
```

| Remote host | Forge | CLI |
|---|---|---|
| your Gitea host (e.g. `git.<domain>`) | Gitea | `tea` |
| `gitlab.com` or a GitLab host | GitLab | `glab` |
| `github.com` | GitHub | `gh` |

When in doubt, `glab repo view` / `tea repos ls` / `gh repo view` tells which login works. A GitHub repo that is only a
**push mirror** of Gitea is never worked on directly: use the Gitea origin.

Commands per forge are in [references/forges.md](references/forges.md). Read it before the first forge command in a
session.

**Git profile.** Look for a `## Git profile` block in the repo's `CLAUDE.md` or `AGENTS.md`. Every key is optional, and
missing keys take the default shown:

```text
## Git profile
issue-first: yes                 # yes | no (then branches are <type>/<slug>)
branch: <issue>-<slug>           # or <type>/<slug>
merge: fast-forward-only         # fast-forward-only | merge | squash
auto-merge: docs,deps-minor,planned  # the agent-merged classes (top of this skill), or none
commit-style: reasoned-list      # reasoned-list | finding-prose | <path to repo skill>
default-branch: main             # the branch PRs target and releases come from
maintenance-branch: none         # none | a long-lived hotfix branch (§5)
merge-back: none                 # none | mr: the maintenance branch returns to the default one by MR (§5)
tags: none                       # none | vX.Y.Z | <env>.<app>.<X.Y.Z> | <path to repo release skill>
tags-unasked: none               # none | the tag patterns the agent may push once asked to (§5)
release: none                    # none | page | goreleaser: what CI makes of a vX.Y.Z tag (§4)
image: none                      # or <registry>/<owner>/<name>, pushed by CI on tags and main
gate: make audit                 # the check run before push and in CI (make lint runs on commit)
deploy: <how a change reaches production, e.g. "infra repo chart, via a Renovate PR">
rust-analyzer: mason             # or rustup, for pinned/nightly toolchains
```

Below, **`main`** and **the default branch** mean the profile's `default-branch:`, and **the target branch** is the
branch a change is based on and merged into: the default branch, or the maintenance branch (§5). Without
`maintenance-branch:` the target is always the default branch.

## 1. Before any development: issue → branch → draft PR

Every change goes through an issue and a PR or MR. That includes config, CI, docs and skills.

- Never commit to the default or maintenance branch.
- Never start on an unrelated branch.
- Never edit in the main checkout: it stays on a clean default branch (the profile's `default-branch:`), so several
  agents can work in one repo at once.
  Read-only work (questions, reviews, plans) stays there.

1. **Issue.** Search first; create one only if none exists. Use [templates/issue.md](templates/issue.md) and leave out
   any section that would be empty:

   | Section | Content |
   |---|---|
   | `## Description` | The problem or need, and why it matters now |
   | `## Plan` | The approved plan, verbatim, in the brief format: Goal, Acceptance criteria, Risk tier, `Merge:` line, Steps |
   | `## Details` | Specifics, affected files and environments |
   | `## Challenge` | Risks, manual steps, open questions |
   | `## Reference` | Related issues, PRs/MRs, docs, links |

   Then put the issue on its owner's board when AGENTS.md names one (forges.md, "Add to board"): the forge doesn't
   do it by itself. Only the issue goes on the board. Its PR is linked by `Closes #N`, and Renovate PRs stay off
   boards (§3).

   **The issue body is the brief.** Once the user approves a plan, it goes into `## Plan` as written (edit the issue
   if it was filed earlier). The user reads it on the board, and the `implementer` gets the same text, so there is
   one version of the plan. A step that adds a check, guard or hook names where it goes and the targets or paths it
   must stay out of (a key check for `host/bootstrap`, not `host/apply`, which needs no key). A brief that proposes
   config values (a Git profile, a tool's settings) marks which ones it checked against the repo and which are
   defaults: in hispydevelopteam/PoliciaAPI#181 the default `auto-merge: docs,deps-minor,planned` was proposed, but
   the repo's `docs/renovate.md` keeps Renovate merges manual, so `deps-minor` had to go.

   **Check the risky step before the hand-off.** A brief whose first step fails sends the implementer back as
   `blocked`. Before writing it:
   - a new tool or package pin installs: `mise install` it in a scratch dir (mise's npm backend refuses a package
     when a transitive dependency lost its provenance, `trustPolicy=no-downgrade`);
   - a command line the brief prescribes is the one you ran, with its exact flags (a fresh `--user-data-dir` hangs
     headless Brave, for example);
   - a step that relies on a tool being present in a CI workflow names the file and line that installs it
     (`install_args:` of the mise action, a setup step), read in the workflow, not assumed from `mise.toml`: an
     `install_args: python node` installs only those two (cwchen-twn/career#34).

2. **Branch in its own worktree.** One issue = one branch = one worktree = one PR. Name it `<issue>-<short-slug>`,
   create it from the up-to-date remote target branch under `.claude/worktrees/` (gitignored globally), and move the
   session into it:

   ```bash
   git fetch origin && git worktree add --no-track -b 48-git-flow .claude/worktrees/48-git-flow origin/<target>
   ```

   `--no-track` keeps the branch from tracking `origin/<target>`: the first push sets its own upstream, and a stray
   `git push` can't aim at the target. `.claude/` is gitignored globally, so a file tracked there (a repo skill) is
   added with `git add -f` after `git ls-files --error-unmatch <file>` shows it is already tracked.

   Then `EnterWorktree` with `path: .claude/worktrees/48-git-flow` (not `name`: that picks its own branch name) and
   `mise trust` there, since mise trusts by path. The pre-commit and pre-push hooks live in the shared `.git/hooks`,
   so the gate runs unchanged. A PreToolUse hook (`~/.claude/hooks/main-worktree-guard.sh`) denies Edit/Write in the
   main checkout of a repo with a Git profile; Bash writes (`sed -i`, `git commit`) are on you.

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

   **Status comment.** When work on the issue starts, post **one** comment on it and edit that comment in place at
   each milestone, instead of adding new ones (forges.md, "Status comment"): worktree created, implementer done
   (criteria met/unmet), review, PR opened, CI, merged. It holds the acceptance-criteria checklist and dated one-line
   log entries, so the issue reads as a timeline on the phone. Keep its id for the session; find it again by listing
   the issue's comments. The "worktree created" entry names the worktree's absolute path, so a session resumed under
   another account, with its cwd back in the main checkout, finds it.

3. **Draft PR/MR.** Push and open it as soon as the work is "ready to push" (top of this skill), and keep it a draft
   until the user marks it ready, or until it is an agent-merged PR whose CI passed.
   - **Title:** the conventional subject of the main change, in commit-subject format (§2).
   - **Body:** use [templates/pr.md](templates/pr.md):
     - `Closes #<issue>`;
     - `## What`, with why each change is needed;
     - `## Testing done`, which names the make targets or commands actually run and what is not verified yet;
     - `## Lessons`, the compound step: candidate rules for AGENTS.md, a skill or a hook from this task (the
       implementer's and your own), or "none". Proposed, not applied: the user picks (below);
     - `## Before merge / deploy`, for manual steps;
     - `Merge: agent (agreed in plan)`, only for a `planned` agent-merged PR;
     - the attribution line the session asks for.
   - When the work changes direction, update the body. It must describe what gets merged, not the first draft.

   **Pick the lessons.** When you report the opened PR and its `## Lessons` isn't "none", ask the user which to keep
   in one AskUserQuestion call: `multiSelect` questions listing the lessons, each with where the rule would go (up to
   4 options per question and 4 questions per call; with more lessons, group related ones into one option). Then:
   - file each picked lesson as an issue in the repo that owns the rule (dotfiles for AGENTS.md, skills, agents and
     hooks; project-template for template files), in the brief format, on its owner's board, linking the PR. Lessons
     picked together may share one issue. Filing is tier 2: nothing changes until that issue's own PR merges;
   - add a line under `## Lessons` naming what was filed where (`Filed: cwchen-twn/dotfiles#123`). Skipped lessons
     stay in the body as the record.

## 2. Commits

Pick the style from the profile. Both styles are described in
[references/commit-styles.md](references/commit-styles.md).

- **`reasoned-list` (default):**
  - a past-tense, sentence-case subject that names the intention;
  - a 1–3 sentence reason, then a numbered change list;
  - `Closes #N` or `Refs #N`.
- **`finding-prose`:** the subject states the finding, and the body is prose with measurements. hcloud uses this.

Rules for every style:

- Conventional type: `feat` `fix` `perf` `refactor` `chore` (and `docs`, where the repo uses it).
- **No scope.** `chore(deps):` is Renovate's only.
- No trailing period. Exactly one type.
- **Run `make lint` before committing, and the gate** (profile `gate:`, default `make audit`) **before pushing.**
  - The pre-commit and pre-push hooks usually run them (makefile skill, "Wiring").
  - Fix any failure. **Never use `--no-verify`.**
  - If the hooks need mise's `[env]` (sops-decrypted credentials, say for `terraform init`) and the shell isn't
    mise-activated (an agent's bash), run them under it: `mise exec -- git commit …` and, now that the gate runs on
    push, `mise exec -- git push …`.
  - The hooks can take minutes (a gate with database tests, `make lint` in a fresh worktree). Give `git commit`,
    `git push`, `make lint` and `make audit` the long Bash timeout (600000 ms), so a slow hook isn't read as a hang
    and the call doesn't move to the background.
- Confirm each commit with `git log -1 --oneline`: rtk shortens the commit output to `ok`, which doesn't say whether
  the commit landed or which one it amended.
- After a commit the hook refused, no commit exists: check `git log -1` before any `--amend`, or it rewrites the
  previous commit. Never combine `-m` with `--amend --no-edit` (`-m` wins).
- Each commit must stand on its own: with fast-forward merges, `main` gets the branch's commits as they are.
- **Fold a fix into an earlier local commit** (one that broke a test, say) only while the branch is unpushed. In a
  worktree `git rebase -i --autosquash` is refused (the guard rejects `GIT_SEQUENCE_EDITOR`), so, one call each:
  `git branch <backup>`, `git reset --hard <commit>`, the fix, `git commit --amend --no-edit`, then
  `git cherry-pick <commit>..<backup>` for the later commits. `git diff <backup> HEAD` must show only the fix before
  `git branch -D <backup>`. Pushed commits get a follow-up commit instead (§3).
- End with the Co-Authored-By line the session asks for.

## 3. Merge

- **`fast-forward-only` (default):** no merge commit, no squash. Merge through the forge, never by pushing `main`
  (the forms are in `forges.md`; **`tea pulls merge`'s default style creates a merge commit**, so don't use it bare).
  1. **Fast-forward.** On Gitea, the merge API with `"Do":"fast-forward-only"`.
  2. **The target moved** (Gitea answers 405 or 409): **don't rebase locally and don't force-push.** Merge with
     `"Do":"rebase"`: Gitea rebases the branch onto the target on the server and fast-forwards. History stays linear;
     only the committer is rewritten. Never on a merge-back PR (§5): build a new merge-back branch instead.
  3. **The server rebase conflicts:** stop and report. Never resolve it with a force-push.

  On GitLab the same fallback is `glab mr merge <n> --rebase --yes` (forges.md), with the same merge-back exception.
  GitHub has no server-side fallback here: a local `git rebase origin/<target>` and `git push --force-with-lease` of
  the branch run only when the user asks.
- After the merge: `ExitWorktree` with `action: keep` (back to the main checkout; in a session that started inside
  the worktree it is a no-op, so prefix each command with `git -C <main checkout>`), then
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

What the agent does unasked, and what waits for the user:

| Unasked | Only when asked |
|---|---|
| issue, branch and its worktree (and removing both after the merge), the issue's status comment, commits, push the issue branch and open its draft PR once ready to push, merge an agent-merged PR (docs, Renovate patch/minor, `planned`) once CI passed, `make release` preview, watching CI, reporting | force-push, push to `main`, mark any other PR ready or merge it, `make release … confirm=yes`, merge an infra bump PR, deploy |

## 5. Multi-branch flow (profile `maintenance-branch:` or a `default-branch:` other than `main`)

For a repo with a long-lived hotfix branch next to its default branch, where tags may deploy. The repo's release skill
(profile `tags: <path>`) names its tag kinds, versioning and conflict policy; this section is the flow around them.

- **Target choice.** A fix the deployed version needs now targets the maintenance branch; everything else targets the
  default branch. The worktree is based on `origin/<target>` (§1) and its PR/MR targets the same branch.
- **No pipeline on the maintenance branch.** A repo may run MR pipelines only for MRs into the default branch. An MR
  into the maintenance branch then takes the `no-ci` path (Watch CI): the profile's gate must have run locally, and
  `## Testing done` names it.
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
