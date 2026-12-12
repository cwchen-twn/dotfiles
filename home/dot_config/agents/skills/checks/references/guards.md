# Review a guard that parses shell text after each fix, and stop at the known limits

A guard or hook that parses shell text (a command string, a heredoc, quotes, substitutions) opens new gaps with each
fix: the fix adds parsing, and the new parsing has its own holes. After fixing review findings in one, review the fix
commit's own range before pushing, not only the whole branch: `/code-review` on `<before>...<after>`, pinned to the
two hashes so a later commit doesn't move it.

The loop ends when the gaps left are ones the guard's design accepts: an ask-not-deny guard over a list that is never
complete (`rules/claude-config.md`, the allowlist bullet) has spellings it can't read. List them as known limits in
the PR body, and don't start another round for them.

Example: cwchen-twn/dotfiles#293 (#282), the Bash main-worktree guard. The branch review found 9 issues, fixed in
8a9e1a6; that commit's range review found 3 regressions (fixed in f15b922), and f15b922's range review 2 more
(884933d). Only the range reviews caught them.
