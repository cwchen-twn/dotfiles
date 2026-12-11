---
name: makefile
description: The Makefile is every project's single task interface, with the same targets everywhere (help, init, tidy, lint, test, audit, build, run, updatedep, test/e2e, plan/diff/deploy). Use when scaffolding a new repo, adding a script or recurring command to a project, wiring pre-commit or CI checks, retrofitting a repo that has no Makefile, or when unsure how to build, test or run a project. Run `make help` first in any repo that has one.
---

# Makefile: one task interface for every project

**Who does what**, with nothing done twice:

| Tool | Owns |
|---|---|
| **mise** (`mise.toml`) | tool and runtime versions |
| **Make** | every task: build, test, lint, run, deploy, maintenance scripts |
| **Mason** (nvim) | editor language servers |

- Don't use mise tasks or package.json scripts as an entry point. A `package.json` script may exist, but **a make
  target wraps it**.
- pre-commit, CI and humans all call the same targets, so "works locally" means "works in CI".

## Using an existing Makefile

1. Run `make help`.
2. Use the targets: `make test`, not `go test ./...`. Where `make test/docker` or `make test/e2e/docker` exists, run
   the database, OCR and e2e tests through it, never a hand-built `docker run`: without `TEST_DATABASE_URL` such tests
   skip silently, so a local `make test` can pass without running them. E2e suites on loop devices need a privileged
   container with a live `/dev`: [references/privileged-containers.md](references/privileged-containers.md).
3. **`make audit` is the gate**, run before every push (pre-push hook) and in CI; `make lint` runs on every commit.
   Fix what they report; never bypass them (`--no-verify`).
4. A new script or recurring command becomes a target with a `##` help line, not a loose shell file. A long script can
   live in `scripts/`, with a target that calls it.

## The contract

Every repo provides the targets that apply to it, under exactly these names:

| Target | Meaning | Writes files? |
|---|---|---|
| `help` | default goal; lists `##` lines | no |
| `init` | `mise install`, dependency install, `pre-commit install --hook-type pre-commit --hook-type pre-push`. Idempotent | yes |
| `tidy` | format code, tidy modules and lockfiles | yes |
| `lint` | static checks only, quick enough for every commit (seconds): formatters' check mode, linters, file hygiene | no |
| `test` | unit and integration tests | no |
| `audit` | **the gate**: `lint` + `test` + vulnerability and secret scans + "is it tidy" checks (`go mod tidy -diff`, `gofmt -l`, `cargo fmt --check`) | no |
| `build` | build artifacts (`build/dev`, `build/prod` when they differ) | yes |
| `run` | run locally (`run/live` = hot reload) | – |
| `updatedep` | update dependencies to latest, by hand (Renovate does it on its schedule, see AGENTS.md) | yes |
| `upgradeable` | list what could be updated | no |
| `test/e2e` | Playwright specs (web apps) | no |
| `test/docker`, `test/e2e/docker` | `test` and `test/e2e` inside the CI image, against a throwaway Postgres: the way to run tests that need a database, OCR or a browser locally | no |
| `clean` | remove build output | yes |
| `release` | preview the `vX.Y.Z` tag message; with `confirm=yes`, tag `main` and push (CI then publishes) | tag |
| `dist` | the files a `release: page` release attaches, in `dist/` | yes |
| infra: `plan`, `diff` | `terraform plan`, `helm diff`: read-only | no |
| infra: `deploy …` | applies changes. **Requires `confirm=yes`** | yes |

**A test target never writes tracked files unprompted.** A run that re-captures fixtures or golden files into the repo
leaves the tree dirty on every run. Such a target writes to a scratch dir (under `build/`) by default, and rewrites
the tracked files only when a variable asks: `make test/e2e/docker update=1`. Golden and fixture updates are opt-in.

Any other target uses a `group/action` name: `db/reset`, `migrations/new`, `upgrade/go`, `frontend/build`.

Apps with generated media add `assets/build` (generate the manifest's missing entries through `mint`) and
`assets/icons` (derive icon sizes from the master). Both write committed files and are never part of `audit` or CI;
the `mint` skill has the recipe.

## Style

Start from [templates/Makefile.base](templates/Makefile.base), then add a snippet per stack from `templates/` (`go.mk`,
`python-uv.mk`, `python-scripts.mk`, `bun.mk`, `rust.mk`, `terraform.mk`, `helm.mk`, `ansible.mk`). Paste the snippets
in, rather than using `include`, so the file stays self-contained and readable. Lint a stack from its first file:
`python-scripts.mk` (standard-library scripts, no uv) brings ruff, its pin and its config with the first script.

- **Go:** `go.mk` pins staticcheck and govulncheck as `tool` directives in `go.mod` (`go get -tool <pkg>@latest`, run
  with `go tool staticcheck`), never `go run …@latest`, and unexports `GOROOT GOBIN` so a mise-activated shell's other
  go version can't break the pinned one.
- `##<target>: <description>` directly above each target. This is what `help` prints; the description must not contain
  `:`.
- `.PHONY:` for every target that isn't a file.
- `-include .env` for local settings. Commit `.env.example`, never `.env`.
- **Parameters** are `name=value`. Fail clearly when one is missing:

  ```make
  @test -n "$(name)" || { echo "usage: make migrations/new name=<name>"; exit 1; }
  ```

- **Destructive targets** (dropping data, deploying, force-pushing anything) require `confirm=yes` and print what they
  will do first.
- **A target a permission rule allows** (`Bash(make release/snapshot*)` in `.claude/settings.json`, so it runs
  unasked): its command line can add goals, variables and flags that run any command. It gets a parse-time guard, a
  recipe that reads values from the environment, and ask rules for what runs before the guard:
  [references/allowed-targets.md](references/allowed-targets.md).
- **Portability:** recipes must work with GNU Make **3.81**, which is what macOS ships.
  - No `.ONESHELL`, `::=`, `!=`, `$(file …)` or other 4.x-only features.
  - Each recipe line is its own `sh` shell, so chain with `&&` or `\`.
  - Use POSIX `sh` syntax, not bash.
- **Don't install tools with curl** in `init`. Pin them in `mise.toml` and run `mise install`.
- Keep targets thin and readable. Move logic longer than about 10 lines into `scripts/<name>.sh`.
- **`pipefail` and partial output** (scripts with `set -o pipefail`, recipes with `.SHELLFLAGS := -eo pipefail -c`):
  a producer that prints and then exits non-zero fails the whole pipeline. `sed … a b | head -n1` exits 2 when `b`
  is missing, though it printed `a`'s match, and `yes | head -n1` fails on SIGPIPE. A `|| x=default` after it then
  replaces output that was there. When partial output is the point, wrap the producer and say why in a comment:
  `{ sed … a b 2>/dev/null || true; } | head -n1`. Example: the profile lookup in
  `home/dot_claude/hooks/executable_main-worktree-guard.sh` (cwchen-twn/dotfiles#231).
- **Network targets** (a target that calls external services: a scan, a scrape, an API sync):
  - never part of `test` or `audit`: tests use fixtures;
  - a request cap and a per-host delay;
  - a response cache that keeps failures too, so a rerun doesn't probe the same dead hosts again;
  - a smoke mode for the first run (`sources=<one>` or a small cap), before the full run that may take many minutes.
- **A PDF meant for machines** (a CV for an ATS, a report others parse): the target checks the extracted text
  (`pdftotext`), not only the rendering. Fonts can map ASCII `-` to U+2010 or U+2011, or leave soft hyphens or `?`,
  and a keyword search then misses words that look right on the page. Changing the font is the fix that worked.
- **A lint that greps for a word** (stale mentions of a retired tool): a file allowlist ends up listing nearly every
  file, which are exactly the ones the stale sentences are in. Allowlist by path only the topic's own home, add a
  per-line allowlist keyed on `(path, substring of the line)`, never line numbers, and fail on any entry that
  matches no line, so the list can't rot. Example: `catopia/hcloud` `scripts/check-cloud-init-mentions.py`.
- **Checks of references** (a tailored CV citing the career record, docs citing code, a generated page citing its
  data):
  - every committed artifact that cites a source or is derived from one gets a check in `make test`, so a source
    edit that breaks it fails the gate in the same commit, not at the next code review;
  - the reference anchors on content (a quoted excerpt the check finds in the source), never on a line number or an
    index, which still resolves to some other text after an edit;
  - the checker reports every reference it cannot parse (an excerpt wrapped onto the next line, one followed by a
    period) as an error, rather than skipping it. Its tests feed one malformed input per form the checker accepts
    and expect a failure from each.
- **A check that measures a layout from its output** (a text block's right edge, a line pitch, a margin, read from
  a rendered PDF or page): take the reference value as the most common one, refined within the tolerance, never the
  maximum or minimum. One outlier (an overfull line, a header) moves an extreme, and every real match then falls
  outside the tolerance, so the check never fires. Example: `cwchen-twn/career#29`, where one zh-CN line 6.7 pt past
  the margin set the "right edge" and hid every full last line.

## Wiring

- **pre-commit** (`.pre-commit-config.yaml`): `make lint` on commit, `make audit` on push, as local hooks. The gate's
  tests (a database, a browser) can take minutes, too long to pay on every commit, docs-only ones included.

  ```yaml
  default_install_hook_types: [pre-commit, pre-push]
  default_stages: [pre-commit]   # the file-check hooks run on commit only, not again on push

  repos:
    - repo: local
      hooks:
        - id: make-lint
          name: make lint
          entry: make lint
          language: system
          stages: [pre-commit]
          pass_filenames: false   # one run per commit, not one per batch of files
          require_serial: true
          always_run: true
        - id: make-audit
          name: make audit
          entry: make audit
          language: system
          stages: [pre-push]
          pass_filenames: false
          require_serial: true
          always_run: true
  ```

  A `lint/hygiene` target that runs the file hooks on every file skips both (`SKIP=make-lint,make-audit,...`), or
  they recurse.

  A script that make targets or hooks call finds the repo root from its own path
  (`cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd`) or from make's `$(CURDIR)` passed in, never with
  `git rev-parse --show-toplevel`. In a worktree the hook exports `GIT_DIR`, so `git -C <subdir> rev-parse
  --show-toplevel` answers the subdir, and the script fails only under the hook, not when run by hand.

  **Tests that call git** on a fixture repo of their own (`git init` in a temp folder) run it with every inherited
  `GIT_*` variable dropped, `GIT_CONFIG_GLOBAL` and `GIT_CONFIG_SYSTEM` set to `/dev/null`, `GIT_CEILING_DIRECTORIES=/`
  and `-C <fixture>`, and assert that `git init` made the fixture's own `.git`. Under a git hook (pre-commit or
  pre-push) git exports `GIT_DIR` and `GIT_INDEX_FILE`, so a bare `git init` and `git add -A` write to the real
  repository: its index takes the fixture tree and the shared config gets `core.bare=true`, which breaks the main
  checkout. The test passes when run by hand and fails only inside the hook. A script that runs `git -C <root>` drops
  the inherited `GIT_*` variables too. Example: `cwchen-twn/career`'s `tests/test_align.py` (`Since.git`) and
  `scripts/jobscan/align.py` (`GIT_ENV`), and `cwchen-twn/dotfiles`'s `scripts/check-claude-next.sh`, which unsets every
  `GIT_*` before its fixtures' `git init` and `git remote add`: under the hook they hit the real repository
  (cwchen-twn/dotfiles#216). To check it, run the tests with `GIT_DIR` and `GIT_INDEX_FILE` pointed at a decoy repo
  (`git init decoy`) and confirm the decoy's index, config and refs are unchanged.

- **CI** (Gitea, GitHub or GitLab): the job runs `mise install` (or the setup actions), then `make audit`, plus
  `make test/e2e` and `make build` where relevant. CI does nothing that isn't a make target.
  - Trigger on `push: branches: [main]` and `pull_request`, not on every push: a PR branch push would run twice.
  - Docs-only changes may skip it (`paths-ignore`: `"*.md"`, `"**/*.md"`, `docs/**`) when no branch protection
    requires the check; the pre-commit `make lint` still covers markdown.
  - A step that runs Claude (`claude -p`) on untrusted input follows [references/ci-agents.md](references/ci-agents.md).
- **A CI job in the repo's own image** has to bootstrap: the image workflow pushes `:main` only from `main` (pull
  requests build it without pushing), so the PR that points `ci.yaml` at the image can't run until the image exists.
  Land the image workflow first, in its own PR; the PR that switches `ci.yaml` follows.
- **A Gitea Actions job that needs a privileged container** (loop devices, `--device`, extra capabilities) needs a
  runner of its own. gitea/runner's `container.privileged` is runner-wide; with it off, a workflow's
  `container.options` `--privileged`, `--device` and `--cap-add` are ignored without an error. Register a separate
  runner with `container.privileged: true`, a label only those jobs use (not `linux`, which every other job picks),
  and a token scoped to the repos that may run privileged jobs: repo-level, or org-level for an org that holds only
  those repos. A user-level token serves every repo the user owns, and any of them can then pick the label. Example:
  hispydevelopteam/PoliciaAPI's `k8s/helm/gitea-runner/values-privileged.yaml` and its README (PoliciaAPI#174).
- **A throwaway Postgres for tests** (a container a script or target starts) is ready when `psql -c 'select 1'`
  succeeds 3 times in a row, not when `pg_isready` answers: the image's entrypoint runs an init server, then restarts
  the real one, and `pg_isready` can answer the init run, so tests fail intermittently.
- **The repo's CLAUDE.md** lists the main targets, with one line each, under a "Commands" heading.
- **Git profile:** `gate: make audit` (pre-push and CI; `make lint` on commit). See the git-flow skill.
- **Releases** (profile `tags: vX.Y.Z`): copy [templates/release.sh](templates/release.sh) to `scripts/release.sh`
  and paste [templates/release.mk](templates/release.mk). `make release` only tags; the tag push starts CI, which
  builds the image and creates the release page (git-flow, `references/release-tags.md`). Add `dist` only for
  `release: page` with files to attach.

## Retrofitting a repo

1. Inventory how the repo is driven today: README commands, `scripts/`, `package.json` scripts, CI steps, pre-commit
   hooks.
2. Map each one to a contract target, or to a `group/action` name. **Keep behaviour identical**, because CI depends on
   it.
3. Point CI and pre-commit at the targets.
4. Update the README and CLAUDE.md, and verify that `make help` and `make audit` work.
5. Ship it through git-flow as a `chore:` PR.
