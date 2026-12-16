# The Git profile block

Moved from §0 of SKILL.md.

**Git profile.** Look for a `## Git profile` block in the repo's `CLAUDE.md` or `AGENTS.md`. Every key is optional, and
missing keys take the default shown:

```text
## Git profile
issue-first: yes                 # yes | no (then branches are <type>/<slug>)
branch: <issue>-<slug>           # or <type>/<slug>
merge: fast-forward-only         # fast-forward-only | merge | squash
auto-merge: docs,deps-minor,planned  # the agent-merged classes (top of this skill), or none
commit-style: reasoned-list      # reasoned-list | finding-prose | <path to repo skill>
default-branch: main             # the branch PRs target and releases come from
maintenance-branch: none         # none | a long-lived hotfix branch (§5)
merge-back: none                 # none | mr: the maintenance branch returns to the default one by MR (§5)
tags: none                       # none | vX.Y.Z | <env>.<app>.<X.Y.Z> | <path to repo release skill>
tags-unasked: none               # none | the tag patterns the agent may push once asked to (§5)
release: none                    # none | page | goreleaser: what CI makes of a vX.Y.Z tag (§4)
image: none                      # or <registry>/<owner>/<name>, pushed by CI on tags and main
gate: make audit                 # the check run before push and in CI (make lint runs on commit)
deploy: <how a change reaches production, e.g. "infra repo chart, via a Renovate PR">
rust-analyzer: mason             # or rustup, for pinned/nightly toolchains
standard: full                   # full | light | none: which rules of standard.md agents-doctor applies
waive: <rule-id> <reason>        # repeatable: one rule the repo is excused from, with the reason (a reason is required)
```
