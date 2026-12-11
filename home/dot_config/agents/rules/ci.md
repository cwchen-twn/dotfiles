---
paths:
  - "**/.gitea/workflows/**"
  - "**/.github/workflows/**"
  - "**/.gitlab-ci.yml"
---

# CI workflows

- **An agent run unattended in CI on untrusted input** (`claude -p` in a workflow) follows the makefile skill's
  `references/ci-agents.md`: permission rules checked headlessly first, no network, only its own secret, a guard
  that allowlists exact paths, and named files and config for any tool that runs after it.
