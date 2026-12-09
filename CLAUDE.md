# CLAUDE.md

Personal dotfiles for Debian/Ubuntu and macOS: chezmoi deploys `home/` (`.chezmoiroot`), Ansible (`ansible/`)
installs system packages, mise manages CLI tools and runtimes. This file is not deployed. The README's "Layout" and
"Where things come from" sections are the map; the shared agent rules are `home/dot_config/agents/AGENTS.md`.

**Public repo:** no secrets, internal hostnames or IPs in files or commit messages. Secrets are age-encrypted chezmoi
files (`encrypted_*.age`).

## Commands

Tool versions are pinned in `mise.toml`; the Makefile puts them first on PATH. Run `make help` for the full list.

- `make init`: install the pinned tools and the pre-commit hooks (once per clone).
- `make tidy`: format scripts (shfmt), fish, Lua (stylua), Python (ruff) and Markdown.
- `make lint`: shellcheck, shfmt, fish, stylua, ruff, ansible-lint, markdownlint, actionlint, the public-repo check
  and the pre-commit file checks. chezmoi templates are rendered first (`build/rendered/`) and linted as output.
- `make test`: dry-run `chezmoi apply` of the whole source state into an empty directory, every option selected
  (`ci/chezmoi.toml`), and a check that every stack snippet in the makefile skill's `templates/` has a rule for
  each contract target `Makefile.base` fans out.
- `make audit`: the gate, `lint` + `test` + gitleaks over the history. Never bypassed.
- `make apply/dry`: what `chezmoi apply` would change on this machine.

## chezmoi scripts

`run_onchange_` scripts do work keyed to the source (install packages, build a cache): they rerun only when their own
text or a hashed input changes. A check for state that can drift outside chezmoi (a symlink a tool may replace with a
real file, a file another program edits) goes in a `run_after_` script instead, which runs on every apply, so keep it
cheap and idempotent. Example: `run_after_39-claude-profiles`.

## fish PATH

`fish_add_path -g -a <dir>` appends only within `fish_user_paths`, and fish puts all of `fish_user_paths` before the
whole of `$PATH`: the dir still lands before `/usr/bin`. A path meant to go after `/usr/bin` uses `-P -a`, which
appends to `$PATH` itself (`home/dot_config/fish/config.fish.tmpl`).

`fish_add_path` silently skips a dir that doesn't exist, so a check of PATH order that adds a missing dir (`~/go/bin`
on a machine without Go) prints nothing about it and looks as if it passed. Such a check uses a dir that exists (an
existing stand-in dir, or `mkdir -p` it first) and fails when that dir is missing from the output.

## Git profile

Overrides for the shared `git-flow` skill (`home/dot_config/agents/skills/git-flow`):

```text
issue-first: yes                 # every change: issue -> <issue>-<slug> branch -> PR -> merge
branch: <issue>-<slug>
merge: fast-forward-only
commit-style: .claude/skills/commit-style
tags: none
gate: make audit                 # pre-commit hook and Gitea Actions (.gitea/workflows/ci.yaml)
deploy: chezmoi apply on each machine (scripts in home/.chezmoiscripts rerun when their inputs change)
```

Gitea (`git.chenantunez.com/cwchen-twn/dotfiles`, `tea`) is the source; GitHub is a push mirror. Issues, PRs and
merges happen on Gitea only.
