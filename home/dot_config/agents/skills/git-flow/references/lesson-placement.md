# Where a lesson goes

Moved from §1 of SKILL.md ("Pick the lessons").

Where a lesson goes, by the first line that fits:

1. A check can enforce it (lint, hook, test, template): do that.
2. It concerns one repo or stack: the repo's CLAUDE.md or `.claude/rules`. A rule that governs files outside its area
   stays in CLAUDE.md or lists those paths too.
3. It concerns one file type: a path-scoped rule (`home/dot_config/agents/rules/`).
4. It concerns one workflow step or subagent: that skill or agent file.
5. It is a new principle for every session: one line in `AGENTS.md`. A new instance of an existing principle only adds
   an example to that principle's reference.
