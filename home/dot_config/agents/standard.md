<!-- markdownlint-disable MD013 -->
## The standard

What a repo and this machine must follow, one rule per section. `agents-doctor` reads it to report drift per repo, and
`scripts/check-budgets.sh` reads its `budget.*` limits. It is deployed beside AGENTS.md, not in `rules/`, so no session
loads it (#414, #416).

A section is `### <rule-id>` followed by `- key: value` lines. A reader treats an unknown key, a missing required key
or a duplicate ID as an ERROR. Required keys are scope, severity, source, added, why and fix, plus levels for a rule of
scope repo and limit for a rule with a limit. Values: scope is repo, cross, machine or dotfiles; levels lists full,
light and none; severity is drift, warn, fail or error; source is `derived: <file>` (read at run time) or
`hand: <where the decision is>`. A rule is capped at warn for its first 30 days after `added`.

### profile.present

- scope: repo
- levels: full, light
- severity: drift
- source: hand: git-flow section 0 (the Git profile block)
- added: 2026-12-11
- why: devflow and the agents read the repo's workflow from its Git profile; without one they fall back to defaults that may not match the repo.
- fix: add a `## Git profile` block to CLAUDE.md or AGENTS.md (git-flow references/profile.md has the keys).

### profile.parse

- scope: repo
- levels: full, light
- severity: drift
- source: derived: devflow's read_profile and scan() (the doctor loads them; the test ties the two parsers)
- added: 2026-12-16
- why: devflow refuses a profile it can't read (a heading with no `key: value` line, an unclosed fence), so every devflow command fails in that repo.
- fix: put the `key: value` lines under the heading, in a fenced block that is closed; the finding names what devflow can't read.

### profile.keys

- scope: repo
- levels: full, light
- severity: drift
- source: derived: git-flow references/profile.md, the keys of its fenced block
- added: 2026-12-16
- why: devflow ignores a key it doesn't know, so a typo such as `auto-merg:` silently falls back to the default.
- fix: rename or remove the key; profile.md's fenced block lists every key.

### profile.auto-merge

- scope: repo
- levels: full, light
- severity: drift
- source: derived: git-flow references/profile.md, the value of its auto-merge: line
- added: 2026-12-16
- why: an unknown agent-merge class never matches, so the PR is treated as one the agent may not merge, or as the default set.
- fix: use only the classes in profile.md's `auto-merge:` default, or `none`.

### makefile.contract

- scope: repo
- levels: full
- severity: drift
- source: derived: makefile skill's Makefile.base, its `# Contract targets:` line
- added: 2026-12-11
- why: every repo answers the same make targets, so an agent, the hooks and CI run any repo without reading its Makefile first.
- fix: define the missing target, as a no-op `@:` where it doesn't apply (the makefile skill's Makefile.base has each).

### makefile.push-gate

- scope: repo
- levels: full
- severity: warn
- source: derived: Makefile.base's audit/push target; hand: the pre-push hook entry in .pre-commit-config.yaml
- added: 2026-12-16
- why: audit checks the working tree, so a push from a dirty tree or another HEAD passes a gate it never ran on the pushed commits.
- fix: add Makefile.base's `audit/push` target and a pre-push hook that runs `make audit/push`.

### gate.target

- scope: repo
- levels: light
- severity: drift
- source: derived: the repo's own Git profile `gate:` line and its Makefile
- added: 2026-12-16
- why: a gate naming a target the Makefile lacks is a gate nobody can run.
- fix: fix the profile's `gate:` to a target that exists, or add the target.

### renovate.preset

- scope: repo
- levels: full
- severity: drift
- source: hand: AGENTS.md, Dependencies move through Renovate
- added: 2026-12-11
- why: dependency updates reach the repo through the self-hosted Renovate runner only when renovate.json extends the shared preset.
- fix: add a renovate.json extending `local>cwchen-twn/renovate-config:fast` (apps, infra) or `:stable` (slow-moving config).

### claude-md.size

- scope: repo
- levels: full, light
- severity: warn
- limit: 12288
- source: hand: user decision 2026-12-16 (#414)
- added: 2026-12-11
- why: CLAUDE.md loads in every session of the repo; past 12 KB it crowds out the task.
- fix: move file-type rules to .claude/rules/ (paths:), one-workflow text to a repo skill; /review-harness proposes the split.

### skills.shadow

- scope: repo
- levels: full, light
- severity: drift
- source: derived: the shared skills folder, home/dot_config/agents/skills/
- added: 2026-12-11
- why: a repo skill with the same name as a shared one hides it in that repo, and the two drift apart.
- fix: delete the repo copy, or rename it if it is a different skill.

### rules.paths

- scope: repo
- levels: full, light
- severity: drift
- source: derived: the tree read (the repo's .claude/rules/ and its files)
- added: 2026-12-11
- why: a rule without `paths:` loads in every session, and a pattern matching no file never loads.
- fix: add `paths:` to the rule's frontmatter, or fix or drop the pattern that matches nothing.

### rules.user-paths

- scope: cross
- severity: drift
- source: derived: ~/.config/agents/rules and the trees of all repos scanned
- added: 2026-12-11
- why: a user-level rule whose patterns match no file in any repo is dead weight in the shared config.
- fix: fix the pattern, or delete the rule item (rules/ and RULES.md name the same patterns).

### path.shadow

- scope: machine
- severity: drift
- source: derived: `chezmoi managed` (the scripts it puts in ~/.local/bin) and PATH
- added: 2026-12-11
- why: a script that a PATH dir ahead of ~/.local/bin shadows runs as another program than the one chezmoi deployed.
- fix: move that dir after ~/.local/bin in PATH (fish: `fish_add_path -P -a`), or remove the shadowing file.

### git.version

- scope: machine
- severity: error
- source: hand: the README's Git section
- added: 2026-12-29
- why: the tag guard is a hook of the global git config, and git before 2.54 ignores it without a word.
- fix: run chezmoi apply (Debian: it links /usr/bin/git to mise's) or brew upgrade git, and put no older git first on PATH.

### git.system

- scope: machine
- severity: error
- source: hand: home/.chezmoiscripts/run_onchange_after_22-git.sh.tmpl
- added: 2026-12-29
- why: a git other than mise's at /usr/bin/git runs for every tool that calls it by path, with no tag guard if it is old.
- fix: chezmoi apply does not rerun its script until the pin changes: README, Git, has the command.

### git.tag-guard

- scope: machine
- severity: error
- source: hand: home/dot_config/git/config.tmpl
- added: 2026-12-29
- why: without the hook section an agent's tag push goes through, and a pushed tag can release or deploy.
- fix: chezmoi apply (the [hook "tag-push-guard"] section and ~/.config/git/tag-push-guard.sh).

### budget.agents-md

- scope: dotfiles
- severity: fail
- limit: 10240
- source: hand: the README's Agent config layers table (#264)
- added: 2026-12-11
- why: AGENTS.md is read whenever it loads; it loads in every session, so its size is the cost of every use.
- fix: cut it, or move the detail to a skill's references/; scripts/check-budgets.sh names the file and its size.

### budget.rule

- scope: dotfiles
- severity: fail
- limit: 4096
- source: hand: the README's Agent config layers table (#264)
- added: 2026-12-11
- why: a path-scoped rule file is read whenever it loads, so its size is the cost of every use.
- fix: cut it, or move the detail to a skill's references/; scripts/check-budgets.sh names the file and its size.

### budget.skill

- scope: dotfiles
- severity: fail
- limit: 12288
- source: hand: the README's Agent config layers table (#264)
- added: 2026-12-11
- why: a skill's SKILL.md is read whenever it loads, so its size is the cost of every use.
- fix: cut it, or move the detail to a skill's references/; scripts/check-budgets.sh names the file and its size.

### budget.agent

- scope: dotfiles
- severity: fail
- limit: 8192
- source: hand: the README's Agent config layers table (#264)
- added: 2026-12-11
- why: an agent definition is read whenever it loads, so its size is the cost of every use.
- fix: cut it, or move the detail to a skill's references/; scripts/check-budgets.sh names the file and its size.

### level.unknown

- scope: repo
- levels: full, light, none
- severity: error
- source: hand: #414 section 3 (levels and waivers)
- added: 2026-12-16
- why: a repo with no profile and no levels-file entry has no level, so no rule can say what applies.
- fix: add the repo to the levels file, or give it a Git profile with `standard: full|light|none`.

### waiver.reason

- scope: repo
- levels: full, light
- severity: error
- source: hand: #414 section 3 (levels and waivers)
- added: 2026-12-16
- why: a waiver without a reason can't be reviewed later, so it only hides drift.
- fix: write the reason after the rule ID: `waive: <rule-id> <reason>`.

### waiver.unknown-id

- scope: repo
- levels: full, light
- severity: error
- source: derived: the rule IDs of this file
- added: 2026-12-16
- why: a waiver naming no rule waives nothing, so the drift it meant to cover is still there, or the rule was renamed.
- fix: use an ID from standard.md, or remove the waiver.

### waiver.stale

- scope: repo
- levels: full, light
- severity: warn
- source: derived: the waived rule's own result on that repo
- added: 2026-12-16
- why: a waiver whose rule passes now hides nothing and would hide the next regression.
- fix: remove the waiver.
