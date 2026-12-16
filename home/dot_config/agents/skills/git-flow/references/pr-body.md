# Draft PR/MR title and body

Moved from §1 of SKILL.md (step 3).

- **Title:** the conventional subject of the main change, in commit-subject format (§2).
- **Body:** use [templates/pr.md](templates/pr.md):
  - `Closes #<issue>`;
  - `## What`, with why each change is needed;
  - `## Testing done`, which names the make targets or commands actually run and what is not verified yet;
  - `## Lessons`, the compound step: candidate rules for AGENTS.md, a skill or a hook from this task (the
       implementer's and your own), or "none". Proposed, not applied: the user picks (below);
  - `## Before merge / deploy`, for manual steps;
  - `Standard: <rule-id>, ...` or `Standard: no repo impact`, in the dotfiles repo only, when the diff touches
    `home/dot_config/agents/` or `home/dot_claude/`: `devflow ready` refuses a PR without it;
  - `Merge: agent (agreed in plan)`, only for a `planned` agent-merged PR;
  - the attribution line the session asks for.

To change one section of an opened PR's body, use `devflow body pr <n> --section "## What" --from FILE` (forges.md).
