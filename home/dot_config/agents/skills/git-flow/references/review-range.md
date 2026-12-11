# The /code-review target

Moved from "Ready to push" in SKILL.md (item 2).

   `/security-review` when auth, input handling, secrets or crypto changed. Every finding is fixed, or listed in the
   PR body. Give `/code-review` its target explicitly: the branch's own changes, as the three-dot range from the
   target branch (`origin/<target>...<branch>`, the changes since the merge base), not the two-dot one
   (`origin/<target>..<branch>`), which shows every commit the target gained since as reverted. In a stacked
   worktree, give the range from the base branch's tip. Check in its output which diff it reviewed before counting
   an empty result as "no blockers": a review of the wrong target also comes back empty.
