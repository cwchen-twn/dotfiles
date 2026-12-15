# Recipe and check patterns

Moved from the "Style" section of SKILL.md.

- **A recipe that captures a pipeline checks its producer on its own line first.** `templates/Makefile.base` sets no
  `SHELL` or `.SHELLFLAGS`, so recipes run in `/bin/sh` without `pipefail`, and in `x=$$(a | b)` only `b`'s status
  counts: when `a` fails, `x` is empty and `test -z "$$x"` passes without checking anything. Run the step that can
  fail by itself before the pipeline (`git rev-parse --is-inside-work-tree >/dev/null`, `test -d src`). Example:
  `templates/go.mk`, `go/lint`, whose gofmt check passed with no `.git` until cwchen-twn/dotfiles#399 added the
  rev-parse line.
  - Makefile.base doesn't set `SHELL := bash` and `.SHELLFLAGS := -eo pipefail -c` (#403): `.SHELLFLAGS` is new in
    GNU Make 3.82 (its NEWS), and macOS ships 3.81, which ignores it and runs `bash -c` with no `pipefail`. The
    recipe would look protected and not be. The stack snippets themselves pass under bash and `pipefail` on make 4.x.
  - A repo that requires make 4.x (mise-pinned or Linux-only) may set both itself; its capturing recipes then fail on
    a failing producer, and partial output needs the next bullet.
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
  matches no line, so the list can't rot. Example: `catopia/hcloud:scripts/check-cloud-init-mentions.py`.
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

- **A throwaway Postgres for tests** (a container a script or target starts) is ready when `psql -c 'select 1'`
  succeeds 3 times in a row, not when `pg_isready` answers: the image's entrypoint runs an init server, then restarts
  the real one, and `pg_isready` can answer the init run, so tests fail intermittently.
- **Tests that write to a database run in `audit` only on an explicit opt-in** (`make audit test_db=1`), never because
  the app's own config file (`hisag.toml`) is present: that file names whatever database the developer uses, and a
  push would create and drop schemas there. Without the opt-in the target prints a loud
  `SKIPPED: database tests (run them with test_db=1, or in CI / make test/docker)` line that names where they do
  run. The opt-in counts only from the command line (`ifeq ($(origin test_db),command line)`): a `test_db=1` left
  in `.env` would turn it on for every push. CI passes it (`make audit test_db=1`) against its own throwaway
  database, or the SKIPPED line holds there too. The opt-in points at a throwaway database (see above), and a
  setup script checks its config names that database (checks skill, `references/fail-loud.md`). Example:
  hispydevelopteam/PoliciaAPI!316 (`test/py/maybe`).

- **A temp or cache dir inside a Go module** (a `TMPDIR` for the gate, a tool cache) starts with `_` or `.`, or sits
  outside the module: `go list ./...`, and so `go vet`, `staticcheck` and `go test`, skip only those and `testdata`,
  so `.go` files a killed run leaves in `build/tmp` (cgo and `-race` work files, `t.TempDir()` contents) fail lint
  and test. `gofmt -l .` skips nothing, so the format check reads git's list instead (`templates/go.mk`, `go/lint`).
  Example: cwchen-twn/catopia-disk 97331b1 (`TMPDIR` in `build/tmp`) and 5c98691 (`build/_tmp`, gofmt over git's
  list).

## Long-running scripts

Moved from `rules/shell.md`.

- **A long child that a trap must stop runs in the background, waited on:** `cmd & pid=$!; wait "$pid"`.
  Bash defers a trapped signal until its foreground child returns, `timeout` puts the child in its own process group
  so the TTY's SIGINT never reaches it, and `wait` returns on a trapped signal. Kill the pid from the `EXIT` trap.
  Example: cwchen-twn/catopia-disk#24, `catopia-disk:scripts/vm-capture/lib.sh` (`ensure_base`, `cleanup`), where
  Ctrl-C did nothing for a 20-40 minute VM install.

- **A unix socket path is limited to 108 bytes** (`sun_path`), and a worktree's
  `.claude/worktrees/<issue>-<slug>/build/...` can pass it. Run the program from the socket's directory and give a
  relative path. Example: cwchen-twn/catopia-disk#19, `start_qemu` in `catopia-disk:scripts/vm-capture/lib.sh`, where
  qemu couldn't create its serial socket.

- **Publish a file without replacing one that appeared meanwhile.** A check made before a long build and a `mv` after
  it replaces whatever showed up in between. Create the final name with `link`, `renameat2(RENAME_NOREPLACE)` or
  `O_EXCL`, and refuse on EEXIST. Example: cwchen-twn/catopia-disk#15, where `iso build` checked the output
  didn't exist, built for minutes, then renamed over a new file.
