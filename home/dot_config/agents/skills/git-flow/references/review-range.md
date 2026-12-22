# The /code-review target

Moved from "Ready to push" in SKILL.md (item 2).

   `/security-review` when auth, input handling, secrets or crypto changed. Every finding is fixed, or listed in the
   PR body. Give `/code-review` its target explicitly: the branch's own changes, as the three-dot range from the
   target branch (`origin/<target>...<branch>`, the changes since the merge base), not the two-dot one
   (`origin/<target>..<branch>`), which shows every commit the target gained since as reverted. In a stacked
   worktree, give the range from the base branch's tip. Check in its output which diff it reviewed before counting
   an empty result as "no blockers": a review of the wrong target also comes back empty.
   An empty result that returns in seconds after one or two tool calls is a review that didn't happen: rerun it once,
   at the same or a higher level, before it counts. Example: PR #275 (#271), where round 1's review came back empty
   after 8 seconds and 2 tool calls, and the rerun (9 calls, 85 seconds) found a real hole (`rules/shell.md`'s
   `paths:` missed `*.go`).

   A review that overlaps the next round gets fixed hashes (`<base-sha>...<tip-sha>`), not the branch name, which
   would pull the next round's commits in mid-review. Example: #280, where round 3 started while round 2's
   `/code-review` ran on `08c711d...8d8eaaf`.

## The level

Always type the level: without one, `/code-review` reuses the last level typed, even in another session, so the
gate's depth is an accident.

- **`medium`** is the default.
- **`high`** for hooks, permissions, auth, secrets, code that runs privileged or touches the host, and anything that
  deletes data.
- **`low`** never counts as the gate, whatever it returns.
- A fix round reviews only the fix's range (`<reviewed-sha>...<tip-sha>`), at the level the change itself needs: a fix
  to a hook or guard is reviewed at `high` too.

The review runs on the main session's model, so a level is also a cost: `high` was about half of the review cost.
Example: in 30 days of local transcripts (#448, mostly Opus 5.5), 53 of 82 `low` runs came back empty, 46 of them
after two tool calls or fewer, and none of the 291 runs at another level or with none typed did.
