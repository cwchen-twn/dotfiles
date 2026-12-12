# The expected set comes from the source of truth

A check that walks a hand-kept list (an allowlist, a registry, a table of covered items) passes for an item nobody
added to the list. Give it a test that takes the expected members from the code and fails, naming each one missing
from the list. A scratch mutation that drops one entry shows that test failing. Example:
hispydevelopteam/PoliciaAPI!314, where the gating tests walked only `GATED_BLUEPRINTS`, and a new test takes every
view that carries `required_permisos` from the code.

The same holds for a check that must skip what a generator wrote (fakes, redactions, test doubles): it takes the
generator's own list of what it wrote and skips a hit only inside one. A shape pattern guesses, and a real value of
that shape passes. Example: cwchen-twn/catopia-disk#20, where masking the scrubber's fakes by shape (`0000xxxx`) took
four review rounds of holes (a real ID shaped like a fake, a `-01` suffix, a neighbouring hex digit). It stopped when
the scrubber returned the fakes it wrote.

A scan that skips a path pattern (`*/.claude/worktrees/*`) matches it against the path relative to the scan's root,
not the absolute path: the root may itself sit inside the skipped directory. The tests run inside an issue worktree,
so an absolute match skipped every fixture and the scan found nothing. Example: `executable_agents-doctor`
(`${g#"$r"}`, cwchen-twn/dotfiles#294).

A check that unions results across inputs is meaningful only over the full set of inputs. agents-doctor checks the
user-level rules against the repos of one run, and run on a single repo argument it reported drift on nearly every
rule: each rule's paths looked dead because that one repo matched few of them. Such a check runs on all the roots, or
says it needs them. Example: cwchen-twn/dotfiles#288, PR #300.
