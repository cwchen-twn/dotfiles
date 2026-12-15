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
  everything else (an exemption inside it too, `checks/references/guards.md`):** a denylist can't close every
  spelling. The push guard (#249, #371) leaked through four review rounds (a second push after `;`, a quoted `git`,
  `pushd`, a sed `e`, a heredoc in a quote) and was dropped for tag-only ask rules; #247's fnmatch rules leaked a
  glued `-qf`, an abbreviated `--del` and `'*:*'`. A guard reads every form of a flag (`--flag value`,
  `--flag=value`, a missing value): see shell.md's flag-form bullet (`--write=/dev/sda`). The Bash main-worktree guard
  gave 74 prompts and 0 catches (#378): check the git state after the call, where the change can be undone.
- **A hook that exits non-zero or times out lets the call through,** so a hook meant to fail toward ask sets an `EXIT`
  trap as well as an `ERR` trap (`set -u` on an empty array under bash 3.2 exits outside the `ERR` trap), and its
  timeout leaves room for its slowest path.
- **A bash hook that parses the command string caps its input length and asks above the cap,** and its test times the
  worst case at the cap: one input per shape the parser handles differently (in #329 many short segments passed while
  one segment of `$(` took 23 s). The cap also bounds the work per finding after the parse (git lookups, #322), and a
  per-character scan, pre-passes included, checks it first. Parse speeds, examples and how to pad a test to the cap:
  `~/.config/agents/skills/checks/references/hook-input-caps.md`.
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
