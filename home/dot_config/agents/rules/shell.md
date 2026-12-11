---
paths:
  - "**/*.sh"
  - "**/*.bash"
  - "**/*.sh.tmpl"
  - "**/Makefile"
  - "**/*.mk"
  - "**/*.py"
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
  puts a ref name (branch, tag, origin/HEAD) or another value read from git or a remote into a command, one a shell
  runs or one the agent is told to run, allowlists it first (`^[A-Za-z0-9._/-]+$`) and falls back to a safe default.
  Pass it to a program as a single argument rather than building a command string from it. Example:
  `home/dot_claude/hooks/executable_main-worktree-guard.sh` (#231), where a default branch named `x;id$(id)` would
  have become part of the command its deny message tells the agent to run.
- **Code that runs privileged or shares a host namespace or mount** (a `--privileged` test container,
  `--network host`, `--pid host`, a bind-mounted host path): the review asks what it creates, removes or replaces
  on the host. A devtmpfs `/dev` there is the host's, as are `/sys`, loop devices and uevents. Prefer a mount (it
  stays in the container's namespace) over a file write. Example: the makefile skill's
  `references/privileged-containers.md`, where `ln -sf pts/ptmx /dev/ptmx` broke every new pty on the host.
