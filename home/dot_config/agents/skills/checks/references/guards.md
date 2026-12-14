# Review a guard that parses shell text after each fix, and stop at the known limits

A guard or hook that parses shell text (a command string, a heredoc, quotes, substitutions) opens new gaps with each
fix: the fix adds parsing, and the new parsing has its own holes. After fixing review findings in one, review the fix
commit's own range before pushing, not only the whole branch: `/code-review` on `<before>...<after>`, pinned to the
two hashes so a later commit doesn't move it.

The loop ends when the gaps left are ones the guard's design accepts: an ask-not-deny guard over a list that is never
complete (`rules/claude-config.md`, the allowlist bullet) has spellings it can't read. List them as known limits in
the PR body, and don't start another round for them.

On a guard over shell text, stop after 3 `/code-review` rounds that still find bypasses: list the bypass classes found
and ask the user whether to keep narrowing or to drop or simplify the exemption, before pushing. Example: #325, where
seven rounds on one exemption each found a narrower bypass (PR #335).

Example: cwchen-twn/dotfiles#293 (#282), the Bash main-worktree guard. The branch review found 9 issues, fixed in
8a9e1a6; that commit's range review found 3 regressions (fixed in f15b922), and f15b922's range review 2 more
(884933d). Only the range reviews caught them.

**An exemption inside a guard (a case it lets through) is a guard too,** and is built as an allowlist from the start,
not as a path or shape rule. In #325 the exemption "a missing dir under `.claude/worktrees/<name>/` is a worktree
being created" fell to three bypasses into the main checkout: a failed `cd` after `;`, `git commit` in a plain
directory there, and a symlink the command makes. It became an allowlisted `git worktree add -b ... &&` chain
(PR #335).
