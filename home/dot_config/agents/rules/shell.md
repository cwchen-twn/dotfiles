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
  puts a ref name (branch, tag, origin/HEAD) or another value read from git or a remote into a command (one a shell
  runs, or one the agent is told to run) allowlists it first (`^[A-Za-z0-9._/-]+$`) and falls back to a safe default.
  Pass it as a single argument, not inside a command string. Example:
  `home/dot_claude/hooks/executable_main-worktree-guard.sh` (#231), where a default branch named `x;id$(id)` would
  have joined the command its deny message tells the agent to run.
- **Code that runs privileged or shares a host namespace or mount** (a `--privileged` test container,
  `--network host`, `--pid host`, a bind-mounted host path): the review asks what it creates, removes or replaces
  on the host. A devtmpfs `/dev` there is the host's, as are `/sys`, loop devices and uevents. Prefer a mount over a
  file write. Example: `~/.config/agents/skills/makefile/references/privileged-containers.md`.
- **A guard over a command line reads every form of a flag** (`--flag value`, `--flag=value`, a missing value) and
  refuses what it can't read. This holds for a test harness or a wrapper too, not only for permission rules.
  Example: cwchen-twn/catopia-disk#15, where a guard matching the exact argument `--write` passed
  `iso build … --write=/dev/sda` as "no write" in a privileged container.
- **Publish a file without replacing one that appeared meanwhile.** A check made before a long build and a `mv` after
  it replaces whatever showed up in between. Create the final name with `link`, `renameat2(RENAME_NOREPLACE)` or
  `O_EXCL`, and refuse on EEXIST. Example: cwchen-twn/catopia-disk#15, where `iso build` checked the output
  didn't exist, built for minutes, then renamed over a new file.
- **A long child that a trap must stop runs in the background, waited on** (`cmd & pid=$!; wait "$pid"`), and
  **a unix socket path is limited to 108 bytes** (`sun_path`): run the program from the socket's directory with a
  relative path. Why, and examples: `~/.config/agents/skills/makefile/references/recipe-patterns.md`, "Long-running
  scripts".
- **In a Claude Code session `grep` is a shell function,** defined by the session (`type grep` shows it), and its
  `-P` path goes to a bundled ugrep with `--encoding=UTF-8` that ignores `LC_ALL=C`. In
  cwchen-twn/dotfiles#271, `LC_ALL=C grep -cP '\xc2\xa0' f` printed 0 on a raw NBSP in the session and 1 in a
  script. A byte-level check uses `LC_ALL=C command grep -c $'\xc2\xa0' f`, or runs as a `build/` script.
- **A sourced shell file without a shebang starts with `# shellcheck shell=bash`** (in its first two lines), or the
  repo's lint skips it: `scripts/shell-files.sh` finds shell files by shebang or that directive. Example:
  `home/dot_claude/hooks/main-worktree-lib.sh`.
- **Under `set -u`, read an array behind its count** (`((${#arr[@]})) && ...`): bash 3.2 (macOS) errors on an empty
  array's `"${arr[@]}"`. See claude-config.md's trap bullet.
- **A newline-delimited list of paths** (a cache or "seen" list in bash) leaves out a name holding a newline both
  when storing and when matching: skipped only on store, `A<NL>B` still matches the stored entries A and B. Example:
  `home/dot_claude/hooks/executable_main-worktree-bash-guard.sh` (#322, bc0aa0e).
