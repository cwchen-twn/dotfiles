# CLAUDE.md

Personal dotfiles for Debian on amd64: chezmoi deploys `home/` (`.chezmoiroot`), Ansible (`ansible/`)
installs system packages, mise manages CLI tools and runtimes. This file is not deployed. The README's "Layout" and
"Where things come from" sections are the map; the shared agent rules are `home/dot_config/agents/AGENTS.md`.

**Public repo:** no secrets, internal hostnames or IPs in files or commit messages. Secrets are age-encrypted chezmoi
files (`encrypted_*.age`).

## Commands

Tool versions are pinned in `mise.toml`; the Makefile puts them first on PATH. ansible-lint is the exception: the
system's copy (`sudo apt install ansible ansible-lint`), so on Debian the Ansible that checks the playbook is the one
that runs it. Run `make help` for the full list.

- `make init`: install the pinned tools and the pre-commit and pre-push hooks (once per clone).
- `make tidy`: format scripts (shfmt), fish, Lua (stylua), Python (ruff) and Markdown.
- `make lint`, run on every commit: shellcheck, shfmt, fish, stylua, ruff, ansible-lint, markdownlint, actionlint, the
  public-repo check, the `no_log: true` of the Ansible tasks that hold the GitHub token, the size budgets and rules
  index of the agent config (README "Agent config layers") and the pre-commit file checks. chezmoi templates are
  rendered first (`build/rendered/`) and linted as output.
- `make test`: dry-run `chezmoi apply` of the whole source state into an empty directory, every option selected
  (`ci/chezmoi.toml`), the budget and rules-index checks' mutation tests, and a check that every stack snippet in the
  makefile skill's `templates/` has a rule for each contract target `Makefile.base` fans out.
- `make audit`: the gate, `lint` + `test` + gitleaks over the history, run before every push and in CI. Never
  bypassed. The pre-push hook runs it as `make audit/push`, which first refuses staged or untracked files and a pushed
  commit that isn't HEAD. pre-commit sets unstaged changes aside while it runs, and only the first ref of a push is
  checked: don't edit during a push, and push one branch per call.
- `make ci/image`: build the CI image (`ci/Dockerfile`, tools only) as `dotfiles-ci:local`.
- `make release version=X.Y.Z summary="…"`: preview the tag; `confirm=yes` pushes it, and CI publishes the image.
- `make apply/dry`: what `chezmoi apply` would change on this machine.

## Machines

`devices.yaml` (repo root) holds each listed machine's `role`, `gui`, `hidpi` and four selection lists; an unlisted
machine answers `chezmoi init`'s questions (README "New machine"). A change to what a key may hold goes in
`home/.chezmoi.toml.tmpl` (the lists and the validation's arguments) and, for headless apps, `headless_apps` in
`ansible/vars/main.yml`.

- A desktop session thing (a file, a script, a task) follows `gui`, never "a desktop app is selected"; a single app's
  files follow `has "<app>" .desktop`. Ansible gets `gui`, `hidpi` and `device_role` (chezmoi's `role`) as extra vars.
- `.chezmoiignore` and `.chezmoiexternal.toml.tmpl` keep `includeTemplate "stale-choices"` first: it stops every command
  while `chezmoi.toml` lags behind `devices.yaml`, before a missing key errors on its own.
- `make chezmoi/test` compares what a machine renders with and without a GUI; `make test/device-roles` templates the
  tasks that depend on the role. A new dependency on either goes into them.

## chezmoi scripts

`run_onchange_` scripts do work keyed to the source (install packages, build a cache): they rerun only when their own
text or a hashed input changes. A check for state that can drift outside chezmoi (a symlink a tool may replace with a
real file, a file another program edits) goes in a `run_after_` script instead, which runs on every apply, so keep it
cheap and idempotent. Example: `run_after_39-claude-profiles`.

chezmoi stops at the first script that fails, and records a `run_onchange_` script as done when it exits 0. A part of
one that may fail without blocking the rest records the failure in a state file and lets the script exit 0; a late
`run_after_` script retries only that part and exits non-zero while it still fails. Example:
`run_after_95-optional-apps`, for the desktop apps of `optional_apps` (`ansible/vars/main.yml`).

**Testing a chezmoi change** by hand runs it into a scratch destination with the CI config and a scratch state, never
this machine's `$HOME`. `$W` is the worktree, `$S` a scratch dir, both absolute:

```bash
mkdir -p "$S/dest/.config/fcitx5"
chezmoi --source "$W/home" --destination "$S/dest" --config "$W/ci/chezmoi.toml" \
  --persistent-state "$S/state.boltdb" apply --no-tty "$S/dest/.config/fcitx5/profile"
```

- The target is absolute because chezmoi resolves a target given to `apply` or `diff` against the cwd, not against
  `--destination`: `.config/fcitx5/profile` fails with "not in destination directory".
- `mkdir -p` first: chezmoi doesn't create a target's missing ancestors in an empty destination, so a file fails with
  "stat …: no such file or directory" and a directory with "mkdir …: no such file or directory". Applying a wider
  directory that does exist, such as `.config`, also applies the encrypted files under it, which fail with the CI
  config's placeholder age identity unless `--exclude encrypted` is given (as `scripts/chezmoi-test.sh` does).

## fish PATH

`fish_add_path -g -a <dir>` appends only within `fish_user_paths`, and fish puts all of `fish_user_paths` before the
whole of `$PATH`: the dir still lands before `/usr/bin`. A path meant to go after `/usr/bin` uses `-P -a`, which
appends to `$PATH` itself (`home/dot_config/fish/config.fish.tmpl`).

`fish_add_path` silently skips a dir that doesn't exist, so a check of PATH order that adds a missing dir (`~/go/bin`
on a machine without Go) prints nothing about it and looks as if it passed. Such a check uses a dir that exists (an
existing stand-in dir, or `mkdir -p` it first) and fails when that dir is missing from the output.

## Packages on Debian testing

The machines track Debian testing, where apt-listbugs blocks installing a package with an open RC bug, FTBFS ones
included. Under Ansible (no tty) it doesn't ask: it pins the package at -30000 and aborts the whole apt transaction.
The bug can also take the package out of testing: an RC bug starts its autoremoval, unless it is a key package (UDD's
autoremovals and key-packages lists say which).

When apt-listbugs blocks a package a role installs, or the package is on the autoremovals list:

1. Check whether it is legacy or replaceable, and drop or replace it in the role first. Example: #217 dropped net-tools,
   which ip and ss cover.
2. Never get a run through by turning apt-listbugs off, adding an `IgnoreRegexp` or pinning the old version: each
   unblocks RC bugs or holds a version back on every machine. A package that's really needed stays held until the bug
   is fixed, and that decision goes to the user.

## The CI image

CI runs in `dotfiles-ci:vX.Y.Z` (`ci/Dockerfile`), which a version tag builds and publishes. Tag a new version
(`make release`, on a `main` commit whose CI passed):

- after the monthly Renovate PR is merged, or any change to `ci/Dockerfile`, `mise.toml`, `.pre-commit-config.yaml` or
  mise's pin. Until then CI still tests the new `mise.toml` pins and hooks, but downloads them on every run;
- when apt's Ansible should move: between tags CI keeps the image's `ansible` and `ansible-lint`, while the machines may
  get newer ones from apt.

Then merge Renovate's PR that moves `ci.yaml` to the new tag; it never merges itself. If Debian testing has dropped the
packages, the existing image keeps working, but a new one can't be built.

## Git profile

Overrides for the shared `git-flow` skill (`home/dot_config/agents/skills/git-flow`):

```text
issue-first: yes                 # every change: issue -> <issue>-<slug> branch -> PR -> merge
branch: <issue>-<slug>
merge: fast-forward-only
commit-style: .claude/skills/commit-style
tags: vX.Y.Z                     # make release; the tag's CI pushes the image, no release page
image: git.chenantunez.com/cwchen-twn/dotfiles-ci  # CI pushes it on tags only (.gitea/workflows/ci-image.yaml)
gate: make audit                 # pre-push hook and Gitea Actions (.gitea/workflows/ci.yaml); make lint on commit
deploy: chezmoi apply on each machine (scripts in home/.chezmoiscripts rerun when their inputs change)
```

Gitea (`git.chenantunez.com/cwchen-twn/dotfiles`, `tea`) is the source; GitHub is a push mirror. Issues, PRs and
merges happen on Gitea only.
