# A rule file that is a symlink

Moved from `rules/claude-config.md`.

**A rule file that is a symlink to a target outside the project never loads from a project's `.claude/rules`,**
with or without `paths:`, absolute or relative (probe: `claude -p` 2.1.345, cwchen-twn/dotfiles#268). A link whose
target is inside the project loads, and so does a user-level `~/.claude/rules` directory link to
`~/.config/agents/rules` (the chezmoi layout). A repo that shares rule files links the whole directory at user
level or keeps the target inside the project.
