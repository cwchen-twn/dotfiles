# A hook that parses the command string caps its input

Moved from `rules/claude-config.md`, whose bullet keeps the rule and points here.

A Claude Code hook that exits non-zero or runs past its timeout lets the call through. The main-worktree guard's timeout
was 20 s (the `main-worktree-bash-guard.sh` entry in `home/dot_claude/settings.json.tmpl`; 10 s until #333, when other
agents' gates running in parallel doubled its test times), so every path through a hook that parses the command string
has to finish well inside it, the slowest included.

The guard and its test were removed in #378 (a state check after the call replaced them). The examples below cite them
as `<path>` at d1bf29a: read one with `git show d1bf29a:<path>`.

## The cap bounds the parse

**A bash hook that parses the command string caps its input length and asks above the cap.** Example:
`home/dot_claude/hooks/executable_main-worktree-bash-guard.sh` (#282) asks above 8000 characters (heredoc bodies
excluded) or 100000 (included). Since #329 a push or pop of a substitution copies nothing, and at the cap the parse runs
about 30 KB a second on plain words (0.3 s). Since #333 a `cd`, `git -C` or `make -C` forks nothing, and the slowest
shapes measured (`(cd)` repeated, `$(cd d)` repeated in one segment, arithmetic, subshells) run at least about 8 KB a
second (1 s; 3 s with a fork per cd); the comment above the caps in the hook holds the measurements. These speeds
hold at the 8000 cap only: each `${s:i:1}` read still costs O(length) (below), so a raised cap is timed again, not
scaled. Before #282 a 26 KB command took 6.7 s, past the 5 s timeout of then.

**The test at the cap times one input per shape the parser handles differently,** not only the longest input: plain
words, many short segments, a long heredoc line, and one segment full of each kind of nesting (`$(...)`, backticks,
quotes inside a substitution, `$((...))`). In #329 the plain-word, many-segment and heredoc tests passed at the cap
while one segment of `$(` took 23 s (backticks 35 s): only that shape reached the code that copied the outer words on
every push and pop (shell.md's stack bullet). Example: `cap-subst-one-segment-*` in
`scripts/check-main-worktree-bash-guard.sh` (PR #330) times `$(` and backticks, and its `timed` fails above a quarter of
the timeout; the other nesting shapes (`$(cd d)`, `$((...))`, quotes inside a substitution) are not timed there yet.

**The timed bound is measured with other agents' gates running, not idle, and it times CPU, not wall-clock.** At a
load of 16 on 4 cores the cases at the cap took 5-9 s of wall time against a 5 s budget, and failed commits that
didn't touch the guard; their CPU time (user + sys, the hook's children included) stayed at 0.5-2.1 s, while a quadratic
scan multiplies it. The budget is a quarter of the hook's wall-clock timeout in CPU, which still holds while the hook
gets a quarter of a core. A check for a specific cost (a fork, a quadratic scan) compares CPU time with a baseline
input of the same length in the same run. Examples: `timed` in `scripts/check-main-worktree-bash-guard.sh` (#344),
and its `cd-no-fork` (PR #346), which compares `(cd)` repeated with `(x)` repeated.

**A CPU budget keeps headroom for load too, and a mutant meant to pass it stops on its own measured cost, not after
a fixed count.** CPU time grows under load as well, only less than wall time: on a 4-core laptop the guard's timed
cases took 1.4-2 times more CPU at a load of about 24 than at about 4 (shared cores, clock speed), against 5-9 times
more wall time. So the budget stays well above the cost measured under load (a quarter of the timeout, 5 s, against
0.5-2.1 s), not just above the idle cost. A mutant with a fixed count of quadratic scans measured 5.77-13.32 s against
the 5 s limit: its low end too close to the limit to fail reliably, and a faster CPU would bring it under. The mutant
instead repeats its scan until its own CPU time (`times`) passes 1.5 times the limit, about 9 s on any machine.
Example: `mutant-quadratic` in `scripts/check-main-worktree-bash-guard.sh` (PR #355), whose `LC_ALL=C` line is
shell.md's `times` bullet.

**A per-character scan, one a pre-pass calls included, checks the cap it relies on before it scans:** `strip_heredocs`
checks 8000 before `heredoc_delim` scans a line. `${s:i:1}` costs O(length) even under `LC_ALL=C` (bare reads: 16 KB
0.61 s, 32 KB 2.16 s; one 98 KB line 24 s, past the 20 s timeout). Example: #309, PR #310;
`scripts/check-main-worktree-bash-guard.sh` times a long heredoc line at each cap (`*-line-herestring`).

## The cap bounds the work per finding

**The cap also bounds the work done per finding after the parse,** the subprocess calls such as git lookups, not only
the characters parsed. 8000 characters held ~2000 redirects (`x>b;` repeated), each target's directory looked up with
git calls of about 10 ms: 19-21 s of lookups (PR #326's table), past the 10 s timeout of then, so a write into the
main checkout at the end of such a command passed. The guard now remembers a directory found not to be a main
checkout and asks at the 33rd distinct lookup (#322, PR #326, b21e191): remembering alone isn't bounded, since a
command can name many distinct existing directories. Count the findings the cap allows, multiply by the cost of
each, and bound that count too.

## Building the input at the cap

**A test that pads input up to a cap budgets the fixture-dependent tail inside the cap, not with a fixed margin.** A
tail holding a path from `mktemp` or `pwd -P` changes length with the machine: a macOS TMPDIR path is ~70 characters.
Fill until the unit plus the tail would pass the cap, then append the tail, and check the built length. Example: `rep`
in `scripts/check-main-worktree-bash-guard.sh` (#322), which also fails when a built command is over 8000.
