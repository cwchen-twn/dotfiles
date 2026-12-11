# File-type rules index

For an agent without a rules loader: before you edit a file matching one of the patterns below, read the rule file
named in its heading (`rules/` beside this file). Claude Code loads these by itself through `~/.claude/rules`, only
when a matching file is read or edited. The index is kept by hand and `make lint` checks it against each rule's
`paths:` frontmatter (`scripts/check-rules-index.sh`): one heading per rule file, one bullet per pattern.

## rules/ci.md: unattended agents in CI

- `**/.gitea/workflows/**`
- `**/.github/workflows/**`
- `**/.gitlab-ci.yml`

## rules/claude-config.md: permission rules, guards and hooks fail toward ask

- `**/.claude/**`
- `**/dot_claude/**`
- `**/settings*.json*`
- `**/hooks/**`

## rules/markdown.md: table pipes, line length

- `**/*.md`

## rules/shell.md: untrusted git names, privileged containers, flag forms, no-replace publish, traps, socket paths

- `**/*.sh`
- `**/*.bash`
- `**/*.sh.tmpl`
- `**/Makefile`
- `**/*.mk`
- `**/*.py`
- `**/*.go`
- `**/*.fish`
- `**/executable_*`
- `**/run_*`
- `**/hooks/**`
- `**/bin/**`
- `**/Dockerfile*`
- `**/*compose*.y*ml`
- `**/.gitea/workflows/**`
- `**/.github/workflows/**`
- `**/.gitlab-ci.yml`
