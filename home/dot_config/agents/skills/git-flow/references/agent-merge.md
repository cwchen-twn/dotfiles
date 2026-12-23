# Agent-merged PRs and watching CI

Moved from the top of SKILL.md. "Ready to push" and "Ask first" stay there.

**Agent-merged PRs.** Merge without asking when all of these hold:

- The PR is in one of these classes, and the profile's `auto-merge:` doesn't leave its class out (`devflow merge` checks
  them against the server, not the PR text):
  - `docs`: the diff touches only Markdown, `docs/` or comments. No code, config or CI, and none of the agents'
    own config (`.claude/`, a `CLAUDE.md`'s rules, `AGENTS.md`, rules, skills, agents, hooks, permissions, settings):
    AGENTS.md makes those `Merge: ask`, even when the diff is Markdown only (hispydevelopteam/PoliciaAPI!308). The
    exception is a plan that adds only an example to a skill's `references/` (`planned`, `Merge: agent`): not a
    `docs` PR, so the plan says so.
  - `deps-minor`: a Renovate PR (`renovate/*`) whose updates are all patch or minor. Never a major.
  - `planned`: the plan the user approved said **Merge: agent**, and the PR body carries the line
    `Merge: agent (agreed in plan)` from the moment the PR is opened. **Every plan that ends in a PR carries a
    `Merge:` line**, whatever the task, with its reason in parentheses. `agent` is the default, and `ask` is only
    for the cases AGENTS.md lists (CI or deploys, infra, secrets, auth, the agents' own config, unrecoverable deletes,
    or the user should see it working first). Decide it while planning: approving the plan is the user's confirmation,
    and a missing line means ask. A PreToolUse hook on ExitPlanMode (`~/.claude/hooks/plan-merge-line.sh`) denies a plan
    without the line or without a reason. Merge in a Bash call of its own, separate from marking the PR ready.
    **Say the decision in chat as well:** the message that presents the plan (and a revised plan after a rejection)
    names it, e.g. "Merge: agent, I merge after CI" or "Merge: ask, you merge". The user approves the chat as much
    as the plan file. The PR report repeats it.
- CI passed on the PR's head commit, and the "Ready to push" reviews left nothing open.

After an auto-mode block, don't retry the same call: add what's missing (the marker line, the ready state) or ask.

**Watch CI.** Right after opening an agent-merged PR, start a background wait on its head commit's CI
(`run_in_background`): `devflow ci-wait <pr>`, whose last line is one word and the line before it the head sha (the
"Wait for CI" row in forges.md has GitHub's). It never merges, and the harness notifies the session
when it exits. Then:

- **success:** `devflow merge <pr>`, in a Bash call of its own. It checks the class and that CI passed on the head sha
  against the server (not the PR text), drops `WIP:` or `Draft:`, merges, and cleans up. A PR outside the classes, or
  green runs without the required status, waits for the user: once they say to merge it, `devflow merge-asked <pr>`,
  without confirming again. Their word covers only the PRs they meant, as they stood. Ask again after a new commit
  (devflow's own server rebase aside), or when CI has no result for the head and they weren't told: `merge-asked` lands
  such a head, so run `devflow ci-wait <pr>` first.
- **no-ci:** no workflow ran for the head commit (its paths filters skipped a docs-only change). A `docs` or `planned`
  PR merges with `devflow merge <pr>` on the pre-push gate alone, and the report says CI didn't run. Any other class
  waits for the user. On GitLab, `devflow merge` refuses when an earlier commit of the MR had a pipeline: that waits
  for the user too.
- **failure, error or timeout:** report the failing job (or the message `devflow` printed) and stop. Don't retry
  the merge.
- **`rebased` from `devflow merge`** (GitLab, exit 10): the target had moved, so GitLab rebased the MR and nothing is
  merged yet; the local branch follows when it was at the MR's head. Start `devflow ci-wait <pr>` for the new head,
  then `devflow merge <pr>` again (`merge-asked` if the user asked for the merge: the same request covers it). On Gitea
  the rebase and the merge are one call. A merge-back PR is never rebased: build a fresh merge-back branch, §5.
- **No final word** (killed, or the output ends without one of the words, whatever the exit code): the wait didn't
  finish. Check the status once by hand and act on it. If it is still pending, don't restart the same loop: report "not
  watching", or schedule a re-check (`ScheduleWakeup` in a `/loop`).
- **Not watching** (the session ends, or the user said to wait): say so in the report ("not watching CI; say
  `merge #N` when it's green"). Never write "I'll merge once CI passes" without a wait running.

Gitea reads a `WIP:` draft as `mergeable: false`; `devflow merge` drops the prefix and re-checks `mergeable`.
