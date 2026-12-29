---
paths:
  - "**/.claude/**"
  - "**/dot_claude/**"
  - "**/settings*.json*"
  - "**/hooks/**"
---

# Claude Code config: permission rules, guards and hooks

- **Permission rules for a flag match it anywhere.** `*` matches any text, and a space before a trailing `*` is part
  of the rule (Claude Code's permissions docs, "Wildcard patterns"). An ask rule `cmd * --flag*` needs text between
  the command and the flag: in cwchen-twn/dotfiles#216 `glab mr merge --squash 5 --yes` slipped past it while the
  allow `glab mr merge * --yes` matched. Write `cmd*--flag*` for a long flag, so a flag before the positional argument
  is caught. For short flags, prescribe long flags only and ask on every short flag the command has, `cmd* -x*`
  (leading space) each: a glued group (`-sy`) then starts with an asked flag. `cmd* -*x*` doesn't work: it also matches
  long flags (`--yes`). Probe the rules before they land: match the prescribed and the
  bypass forms (flag first, glued groups in both orders, `--flag=value`) against the lists. No prescribed form hits an
  ask rule, and every bypass form does. Example: `scripts/test_ask_rules.py` in the dotfiles (`make test/ask-rules`).
- **Guard the effect where it happens, not the command text.** A git pre-push hook sees the refs about to be sent,
  however the push is spelled; ask rules like `*git*push*` prompted on text that only mentioned a push and missed
  `git push origin v1` (#476). An ask rule never starts with `*`.
- **A guard over the agent's commands, a hook or fnmatch rules, allowlists the one form the agent is told to use and
  asks on everything else (an exemption inside it too); prefer checking the state after the call:** a denylist over
  shell text can't close every spelling. The push guard leaked through four review rounds (#371, PR #379), #247's
  fnmatch rules leaked a glued `-qf`, and the Bash main-worktree guard gave 74 prompts and 0 catches (#378). A guard
  reads every form of a flag (shell.md's flag-form bullet). How: `checks/references/guards.md`.
- **A hook that exits non-zero or times out lets the call through,** so a hook meant to fail toward ask sets an `EXIT`
  trap as well as an `ERR` trap (`set -u` on an empty array under bash 3.2 exits outside the `ERR` trap), and its
  timeout leaves room for its slowest path.
- **A PreToolUse hook's `cwd` is the shell's current directory, not the session's start folder** (probe: `claude -p`
  2.1.345). `cd <worktree> && ...` run from the main checkout arrives with the main checkout as `cwd`, so a hook that
  decides by directory follows `cd`, `git -C` and subshells in the command. Example:
  `home/dot_claude/hooks/executable_main-worktree-state.sh`.
- **An allow rule for a make target** (`Bash(make release/snapshot*)`) allows whatever its command line makes make
  run: more goals, `SHELL=`, `x!=cmd`, `-f`. Before allowing one, follow the makefile skill's
  `references/allowed-targets.md` (a parse-time guard, values from the environment, ask rules for what runs first).
- **A protected `.claude` path, also one reached through a symlink, isn't opened by allow rules or
  `additionalDirectories`** (probe: `claude -p` 2.1.346; the denial says "a sensitive file. … resolves through a
  symlink"). Probe with `claude -p --settings <file>` before planning on such a rule. Example: #316.
- **A rule file that is a symlink to a target outside the project never loads from a project's `.claude/rules`.** What
  does load, and the probe: `~/.config/agents/skills/checks/references/rule-file-symlinks.md`.
