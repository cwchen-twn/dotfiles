---
name: handoff
description: Ends a stage and starts the next one in a fresh Claude session. It updates the CLAUDE.md status, files the next stage's issue as its brief with the gate to stop at, launches the session with `claude-next` in a new tmux window, and stops. Use at a stage end (mockups approved, proposal approved, change merged and archived), or when the user says to hand off, continue in a new session or start the next stage.
---

# Handoff: end a stage, launch the next session

A stage boundary is the right place to cut a context: the repo (docs, `openspec/specs/`, the archive) and the issue
already hold what the next stage needs. The stages and their gates are in the table below. At a stage end
you hand off and stop; you don't start the next stage in this session.

**Hand off once the stage's PR is merged.** The next session builds its worktree from `origin/main`, so the stage's
output (docs, the proposal, the archived change) must be there. An agent-merged PR: hand off right after the merge.
A `Merge: ask` PR: stop at "Ready to push", and end the report with "after you merge #N, say `handoff`"; the user's
merge, and that word, start steps 2 to 4.

**Stage handoffs: a stage ends the session, and the agent launches the next one.** A stage's end is the place to cut
a context: the repo and the issue hold the state. At a stage end, run this skill (it updates CLAUDE.md's status, files
the next stage's issue as its brief and runs `claude-next <owner/repo | repo | path> <issue>`, which finds the
checkout by its origin URL under `~/Documents/Gitea` and `~/Documents/Gitlab` and opens a tmux window) and stop. The
next session works until its gate and waits for the user there:

| Stage | Ends when | Next session's stop point (gate) |
|---|---|---|
| Kickoff and product docs | Mockups approved | The proposal is written and `/code-review`ed (§2): the user reviews it |
| OpenSpec proposal | The user approves the proposal | Ready to push (`Merge: ask`: the user merges; `Merge: agent`: after CI) |
| Implementation | PR merged and the change archived | The next proposal (back to row 2) |

The handoff waits for the stage's PR to merge. With `Merge: ask`, the stopped session's report asks the user to
say `handoff` after merging. Small issues (a few lines, a docs fix) stay in one session.

## 1. Status

Before the stage's PR is pushed, commit the repo CLAUDE.md `**Status:**` line on its issue branch: the stage that
starts next (proposal, implementing, released). After the merge the main checkout is read-only. kickoff §4 sets the
first value, product docs.

## 2. The next stage's issue

File it with the git-flow §1 issue template and put it on the owner's board: in a Gitea repo,
`devflow issue <owner/repo> --title … --body-file brief.md` does both, in any repo (never bare `tea issues create`).
Its body is the next session's brief:

- what to do: a `## Description`, and a `## Plan` in the git-flow §1 brief format (Goal, Acceptance criteria, Risk
  tier, `Merge:` line, Steps). For a proposal stage, the plan is the proposal itself, and its `Merge:` line is
  decided while proposing;
- context pointers: `docs/product/`, `openspec/specs/`, the archived change, related issues and PRs;
- constraints the user set;
- for a plan of more than about 10 tasks, the rounds by task group, each reviewed before the next (git-flow
  `references/brief.md`);
- **the gate to stop at**, stated explicitly (a proposal for the user to review; "Ready to push" with its `Merge:`
  line; the next proposal).
- for a proposal stage, the review before that gate: once the proposal validates (`openspec validate --strict`),
  commit it and run `/code-review medium` on the branch's range (`origin/main...<branch>`, git-flow "Ready to push").
  Fix each finding in the proposal, or list it in the PR body, then stop for the user's review. Validation checks the
  format, not the design: in cwchen-twn/catopia-disk#13 a proposal that passed `--strict` still had 10 design bugs
  that the review found (a loop target that could overwrite an internal partition, a task that couldn't be done as
  written).

## 3. Launch

Run `claude-next <owner/repo> <issue>` (a bare repo name or a checkout path also works). It finds the checkout by its
origin URL under the Gitea and GitLab trees (`CLAUDE_NEXT_ROOT`), whatever the directory is called. In tmux it
opens a detached window `<directory>#<issue>` in the checkout and starts `claude` on the issue; the user's focus stays
where it is. Outside tmux it prints the command: pass that on to the user. It refuses when the window already exists:
say so, and don't launch a second one.

## 4. Report and stop

Tell the user the window name, add the same line to the current issue's status comment, and stop. The line goes in
the existing comment (forges.md, "Status comment"): on GitLab the kept note id's `glab api -X PUT` form, not a new
`glab issue note`. The launched session
runs in the user's normal permission mode and waits for the user at the gate.
