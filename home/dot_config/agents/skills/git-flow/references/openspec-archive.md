# OpenSpec archive

Moved from the top of SKILL.md.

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
