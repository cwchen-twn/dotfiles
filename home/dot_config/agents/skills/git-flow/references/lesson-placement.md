# Where a lesson goes

Moved from §1 of SKILL.md ("Pick the lessons").

**The bar, before the list.** File a lesson only if it would recur in another repo or session and no existing line
covers it. An instance of a principle adds an example to that principle's reference, not a sentence. Most lessons are
instances: the story of one incident is not a rule.

**Style.** A rule is an invariant on state ("a file under `home/` that a rule cites exists"), with its story in an
example. Where the state is visible (after the call, in the gate, in CI), a check enforces it; the rule never asks a
session to read command text for a pattern. Example: #378 deleted the shell-text guard, which read command text, and
the check of the state after the call stayed.

**Batch.** Picked lessons are appended to one open `harness lessons YYYY-MM` issue, not filed one by one, and land as
one PR at the monthly harness review. The agents' own config (AGENTS.md, a CLAUDE.md's rules, `.claude/`,
rules, skill text, agent definitions, hooks, permissions, settings) is `Merge: ask`. Only an example added to a skill's
`references/` is `Merge: agent`, so a batch PR is `Merge: ask` as a whole when any item in it is an ask item, and
`Merge: agent` only when every item is a reference example.

Where a lesson goes, by the first line that fits:

1. A check can enforce it (lint, hook, test, template): do that.
2. It concerns one repo or stack: the repo's CLAUDE.md or `.claude/rules`. A rule that governs files outside its area
   stays in CLAUDE.md or lists those paths too.
3. It concerns one file type: a path-scoped rule (`home/dot_config/agents/rules/`).
4. It concerns one workflow step or subagent: that skill or agent file.
5. It is a new principle for every session: one line in `AGENTS.md`. A new instance of an existing principle only adds
   an example to that principle's reference.
