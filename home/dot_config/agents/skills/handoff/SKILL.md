---
name: handoff
description: Ends a stage and starts the next one in a fresh Claude session. It updates the CLAUDE.md status, files the next stage's issue as its brief with the gate to stop at, launches the session with `claude-next` in a new tmux window, and stops. Use at a stage end (mockups approved, proposal approved, change merged and archived), or when the user says to hand off, continue in a new session or start the next stage.
---

# Handoff: end a stage, launch the next session

A stage boundary is the right place to cut a context: the repo (docs, `openspec/specs/`, the archive) and the issue
already hold what the next stage needs. The stages and their gates are in AGENTS.md, "Stage handoffs". At a stage end
you hand off and stop; you don't start the next stage in this session.

## 1. Status

Update the repo CLAUDE.md `**Status:**` line to the stage that starts next (kickoff §4 sets it, no later stage did):
product docs, proposal, implementing, released.

## 2. The next stage's issue

File it with the git-flow §1 issue template, and put it on the owner's board. Its body is the next session's brief:

- what to do, in the `## Description` / `## Plan` shape;
- context pointers: `docs/product/`, `openspec/specs/`, the archived change, related issues and PRs;
- constraints the user set;
- **the gate to stop at**, stated explicitly (a proposal for the user to review; "Ready to push" with its `Merge:`
  line; the next proposal).

## 3. Launch

Run `claude-next <owner/repo> <issue>`. In tmux it opens a detached window `<repo>#<issue>` in the checkout and starts
`claude` on the issue; the user's focus stays where it is. Outside tmux it prints the command: pass that on to the
user. It refuses when the window already exists: say so, and don't launch a second one.

## 4. Report and stop

Tell the user the window name, post the same line on the current issue's status comment, and stop. The launched session
runs in the user's normal permission mode and waits for the user at the gate.
