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
  long flags (`--yes`). Probe the rules before they land: a throwaway script in `build/` matches the prescribed and
  the bypass forms (flag first, glued groups in both orders, `--flag=value`) against the allow and ask lists
  (`fnmatch`). No prescribed form hits an ask rule, and every bypass form does. Example:
  `home/dot_claude/settings.json.tmpl`'s `glab mr merge` ask rules.
- **A guard over shell text, a hook or fnmatch rules, allowlists the one form the agent is told to use and asks on
  everything else:** a denylist of bad forms can't close every spelling. The push guard
  (`home/dot_claude/hooks/executable_push-guard.sh`, #249) started as a denylist, and two reviews found 10 bypasses
  (a second push after `;`, a quoted `git`, `pushd`, a backslash-newline, `@`, `push.default`); #247's fnmatch rules
  showed the same with a glued `-qf`, an abbreviated `--del` and `'*:*'`. A guard reads every form of a flag
  (`--flag value`, `--flag=value`, a missing value): see shell.md's flag-form bullet (`--write=/dev/sda`).
- **A hook that exits non-zero or times out lets the call through,** so a hook meant to fail toward ask sets an `EXIT`
  trap as well as an `ERR` trap (`set -u` on an empty array under bash 3.2 exits outside the `ERR` trap), and its
  timeout leaves room for its slowest path.
- **A bash hook that parses the command string caps its input length and asks above the cap,** and its test times the
  worst case at the cap. Parsing a character per loop turn runs about 5 KB a second: a 26 KB command took 6.7 s, past
  the 5 s timeout of then (now 10 s), which lets the call through. Example:
  `home/dot_claude/hooks/executable_main-worktree-bash-guard.sh` (#282) asks above 8000 characters (heredoc bodies
  excluded) or 100000 (included). A per-character scan, one a pre-pass calls included, checks the cap it relies on
  before it scans: `strip_heredocs` checks 8000 before `heredoc_delim` scans a line. `${s:i:1}` costs O(length) even
  under `LC_ALL=C` (bare reads: 16 KB 0.61 s, 32 KB 2.16 s; one 98 KB line 24 s, past the 10 s timeout).
  Example: #309, PR #310; `scripts/check-main-worktree-bash-guard.sh` times the worst case at the cap.
- **A PreToolUse hook's `cwd` is the shell's current directory, not the session's start folder** (probe: `claude -p`
  2.1.345). `cd <worktree> && ...` run from the main checkout arrives with the main checkout as `cwd`, so a hook that
  decides by directory follows `cd`, `git -C` and subshells in the command. Example: the same hook.
- **An allow rule for a make target** (`Bash(make release/snapshot*)`) allows whatever its command line makes make
  run: more goals, `SHELL=`, `x!=cmd`, `-f`. Before allowing one, follow the makefile skill's
  `references/allowed-targets.md` (a parse-time guard, values from the environment, ask rules for what runs first).
- **A rule file that is a symlink to a target outside the project never loads from a project's `.claude/rules`.** What
  does load, and the probe: `~/.config/agents/skills/checks/references/rule-file-symlinks.md`.
