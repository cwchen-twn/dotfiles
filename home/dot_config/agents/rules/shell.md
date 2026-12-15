---
paths:
  - "**/*.sh"
  - "**/*.sh.tmpl"
  - "**/Makefile"
  - "**/*.mk"
  - "**/*.py"
  - "**/*.go"
  - "**/*.fish"
  - "**/executable_*"
  - "**/run_*"
  - "**/hooks/**"
  - "**/bin/**"
  - "**/Dockerfile*"
  - "**/*compose*.y*ml"
  - "**/.gitea/workflows/**"
  - "**/.github/workflows/**"
  - "**/.gitlab-ci.yml"
---

# Shell scripts and makefiles

- **A name read from git is untrusted once it lands in a command.** Git allows `;`, `$`, a backtick, `&`, `|` and
  quotes in ref names, and origin/HEAD and remote branch names come from the remote. A hook, skill or script that
  puts a ref name or another value read from git or a remote into a command (one a shell runs, or one the agent is
  told to run) allowlists it first (`^[A-Za-z0-9._/-]+$`) and falls back to a safe default. Pass it as a single
  argument, not inside a command string. Example: `home/dot_claude/hooks/executable_main-worktree-guard.sh` (#231),
  where a default branch named `x;id$(id)` would have joined the command its deny message tells the agent to run.
- **Code that runs privileged or shares a host namespace or mount** (a `--privileged` test container,
  `--network host`, `--pid host`, a bind-mounted host path): the review asks what it creates, removes or replaces
  on the host. A devtmpfs `/dev` there is the host's, as are `/sys`, loop devices and uevents. Prefer a mount over a
  file write. Example: `~/.config/agents/skills/makefile/references/privileged-containers.md`.
- **A guard over a command line reads every form of a flag** (`--flag value`, `--flag=value`, a missing value) and
  refuses what it can't read. This holds for a test harness or a wrapper too, not only for permission rules.
  Example: cwchen-twn/catopia-disk#15, where a guard matching the exact argument `--write` passed
  `--write=/dev/sda` in a privileged container.
- **A long child that a trap must stop runs in the background, waited on** (`cmd & pid=$!; wait "$pid"`),
  **a unix socket path is limited to 108 bytes** (`sun_path`): run the program from the socket's directory with a
  relative path, and **a file published after a long build never replaces one that appeared meanwhile** (`link`,
  `renameat2(RENAME_NOREPLACE)` or `O_EXCL`, refuse on EEXIST). Why, and examples:
  `~/.config/agents/skills/makefile/references/recipe-patterns.md`, "Long-running scripts".
- **In a Claude Code session `grep` is a shell function** (`type grep` shows it), and its `-P` path goes to a bundled
  ugrep with `--encoding=UTF-8` that ignores `LC_ALL=C` (#271). A byte-level check uses
  `LC_ALL=C command grep -c $'\xc2\xa0' f`, or runs as a `build/` script.
- **A sourced shell file without a shebang starts with `# shellcheck shell=bash`** (in its first two lines), or the
  repo's lint skips it: `scripts/shell-files.sh` finds shell files by shebang or that directive. Example:
  `home/dot_claude/hooks/main-worktree-lib.sh`.
- **Under `set -u`, read an array behind its count** (`((${#arr[@]})) && ...`): bash 3.2 (macOS) errors on an empty
  array's `"${arr[@]}"`. See claude-config.md's trap bullet.
- **A script that parses `times` or `TIMEFORMAT` output sets `LC_ALL=C`:** both follow `LC_NUMERIC` (`0m8,14s` under
  de_DE). Probe a locale without root: `localedef -i de_DE -f UTF-8 <dir>/de_DE.UTF-8`, then
  `LOCPATH=<dir> LC_ALL=de_DE.UTF-8 <cmd>` (PR #355).
- **Test awk in the image the script runs in:** a runner image may ship mawk, not gawk (`renovate/renovate:*-full`
  does), and a parser tested under gawk can differ there. Example: cwchen-twn/renovate-config#34.
- **`set -e` is off for the whole body of a function called on the left of `||` or `&&`, or in an `if` condition,** so
  its failure paths say `|| return 1`. Example: renovate-config#34, where `discover >file || die` let a failed page
  end the listing silently.
- **Exit codes used as signals avoid 1-3:** jq exits 2 on bad input, so a child's "skipped" as exit 2 read a parse
  error as "skipped" under `set -e`. Example: renovate-config#34, which uses 10 and 11.
