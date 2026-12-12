---
paths:
  - "**/*.md"
---

# Markdown

- **Markdown tables.** A `|` inside a cell, code span included, splits the cell (MD056). Escape it as `\|`
  (markdownlint accepts it; GFM renders `|`) or reword. Example: cwchen-twn/dotfiles#216, where a README table row
  held the usage string `<owner/repo | repo>`.
- **Markdown line length.** `make tidy` doesn't rewrap Markdown: `markdownlint-cli2 --fix` leaves MD013 (line length)
  alone. After an edit, and after moving text to a deeper indent, rewrap a line that grew past the limit (120
  columns) by hand before `make lint`. Example: cwchen-twn/dotfiles#227, where an AGENTS.md edit made a 168-column
  line.
- **A hand-wrapped line never starts a block.** When rewrapping to 120 columns, no continuation line may start with
  `>` (with or without a space after it), or with `#`, `-`, `+`, `*`, `1.` or `1)` followed by a space, even inside a
  code span: it starts a blockquote, heading or list item, which ends the paragraph and the span. The error points
  elsewhere: MD038 (spaces inside a code span) on the next span, MD022/MD025 for `#`, MD004 for `+` and `*`. Probed
  with markdownlint-cli2 v0.24.1; `-x`, `+x`, `*x` and `1.x` without a space don't break. Example: PR #304, `make
  audit >build/audit.log` wrapped before the `>` (MD038).
