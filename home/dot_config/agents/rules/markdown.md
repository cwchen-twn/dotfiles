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
