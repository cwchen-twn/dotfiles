# Shared agent instructions

Agent-agnostic instructions that every coding agent loads (Claude Code imports this from ~/.claude/CLAUDE.md).
Managed by chezmoi: edit with `chezmoi edit ~/.config/agents/AGENTS.md`.

## Machine conventions

- Interactive shell is fish; scripts are bash. Debian/Ubuntu (apt) or macOS (Homebrew).
- CLI tools and language runtimes are managed by mise (`~/.config/mise/config.toml`). Install with
  `mise use -g <tool>`, not with `sudo cp` into /usr/local/bin or ad-hoc curl installers. Project versions belong in the
  project's `mise.toml`.
- Language servers (and the linters nvim uses) are installed by nvim's Mason only, and shared with Claude Code through
  `~/.local/share/nvim/mason/bin` on PATH. Never install a second copy through mise, npm or rustup. Exception: a repo's
  `mise.toml` may pin the linters its `make audit` gate runs, so local runs and CI use the same versions.
- Dotfiles are managed by chezmoi (source: ~/Documents/Gitea/cwchen-twn/dotfiles, public repo). Edit the source, not the
  target file, and never put secrets, internal hostnames or IPs in it. Secrets go in age-encrypted chezmoi files.
- Git forges: GitHub (`gh`), GitLab (`glab`), Gitea (`tea`). The personal Gitea setup (boards, private org) is in
  the git-flow skill's `references/personal-forge.md`.

## Shared skills and rules

Skills live in ~/.config/agents/skills/<name>/SKILL.md and are symlinked into each agent's skills directory. File-type
rules live in ~/.config/agents/rules/<topic>.md, and Claude Code loads one (via ~/.claude/rules) only when it reads or
edits a file matching the rule's `paths:`. Before editing such a file, other agents read RULES.md beside this file,
which names each rule's file patterns, and then the matching rule.

## Working model

Every project is driven the same way. Follow it unless the repo's CLAUDE.md/AGENTS.md says otherwise.

- **Tasks run through make.** Run `make help` first. `make lint` runs on every commit (seconds); `make audit`, the
  gate, runs before every push and in CI, and it is never bypassed (no `--no-verify`). A new script or recurring
  command becomes a make target. See the `makefile` skill.
- **Dependencies move through Renovate.** Every repo carries a `renovate.json` extending
  `local>cwchen-twn/renovate-config:fast` (apps, infra: weekly, mise and CI-pin patches automerge) or `:stable`
  (slow-moving config: one grouped PR a month). The self-hosted runner in `renovate-config` finds it by itself. Its PRs
  are `chore(deps):`.
- **Git runs through the `git-flow` skill:**
  - issue → `<issue>-<slug>` branch in its own worktree (`.claude/worktrees/<issue>-<slug>`) → draft PR/MR →
    fast-forward merge. The main checkout stays on a clean `main`, so several agents can work in one repo; a hook
    denies edits there;
  - the repo's `## Git profile` overrides the defaults. `main` in these rules means its `default-branch:`; a repo with a
    maintenance branch or tags that deploy follows git-flow §5.
  - Commit, push the issue branch and open its draft PR once the gate and reviews pass ("Ready to push").
    Push in its own Bash call, with nothing chained to it.
  - Every plan that will end in a PR ends with a `Merge:` line, decided while planning, not after approval, with
    the reason in parentheses. Approving the plan confirms the line. A hook blocks ExitPlanMode in a repo without it.
    Name the decision in the chat message that presents the plan too ("Merge: agent, I merge after CI").
    - `Merge: agent (<why it is low-risk>)` is the default when none of the `ask` cases applies: docs, comments,
      a small fix or chore, or config for one app or tool. The gate and CI still have to pass.
    - `Merge: ask (<which case>)` only when the change touches CI or deploys, infra, secrets or encryption setup,
      auth, the agents' own config (AGENTS.md, a CLAUDE.md's rules, rules, skills, agents, hooks, permissions,
      settings; an example added to a skill's `references/` is `agent`), or deletes data or state that git can't
      restore, or when the user should see it working before it lands. Name the case; "to be safe" is not a reason.
  - Merge by yourself, once CI passes, only docs-only PRs (never to the agents' own config), Renovate patch/minor PRs
    and PRs whose approved plan said `Merge: agent`. Merge any other PR,
    force-push a branch other than the issue's, or tag only when asked. "Once CI passes" means a background wait on CI
    is running (git-flow `references/agent-merge.md`, "Watch CI"); if none is, say you aren't watching.
  - Merges fast-forward. When `main` has moved, Gitea rebases on the server (`"Do":"rebase"`): never a local rebase
    and force-push.
- **Releases are a tag, and CI publishes them:** `make release version=X.Y.Z` tags `main`, and the tag's CI builds the
  image and the release page. Details in git-flow §4 and `references/personal-forge.md`.
- **Workflow steps with their own skill:**
  - a new idea starts as a conversation in `~/Documents/Gitea`, not in a repo, and `kickoff` creates the repo;
  - new apps or UI features start with `product-docs` (PRD, flows, mockups, then an OpenSpec change);
  - a stage ends the session: `handoff` files the next stage's issue and launches it (its table has the gates);
  - app media (images, icons, video) goes through `mint`, never a provider directly.
- **The main session plans, reviews and decides; the `implementer` implements.** Once the user approves a plan:
  1. Put the plan in the issue body in the brief format (git-flow §1: Goal, Acceptance criteria, Risk tier,
     `Merge:` line, Steps), and create the issue's worktree.
  2. Post the issue's status comment, and edit it in place at each milestone (git-flow §1).
  3. Hand the `implementer` the issue number, the worktree's absolute path and the issue body, and wait. It
     edits, runs the gate and commits; it never pushes or comments. The brief names no model for the Co-Authored-By
     line: the implementer ends its commits with its own session's.
  4. Review its diff and report: "Before a PR" below. Fix small findings yourself, or resume it with `SendMessage`.
     After a second `blocked`, take over.
  5. Push, and open the draft PR with its `## Lessons` (git-flow §1 step 3). When you report it, ask the user which
     lessons to keep, and batch the picked ones into the month's lessons issue (git-flow §1, "Pick the lessons").

  A change of a few lines with no iteration doesn't need the round trip; make it directly. Product docs, mockups and
  other work shaped in conversation with the user stay in the main session too.

  **Review is the bottleneck, not agents.** With 3 or more of your draft PRs awaiting the user's review, say so
  before starting another.
- **Subagents return conclusions, not logs.** Besides the `implementer`, delegate:
  - `test-runner` after a change and before committing (runs `make audit`, reports failures only);
  - `e2e-tester` for web UI flows and mockup comparison (Playwright);
  - `infra-reviewer` before committing Terraform, Helm, Ansible, Kubernetes or CI changes (read-only checks);
  - `perf-auditor` when performance is in question or before a web release (Chrome DevTools traces);
  - `codebase-memory-scout` (or `Explore`) for broad code questions.

  Run independent agents in parallel. Don't delegate what a couple of direct tool calls can answer.
- **Principles for anything that checks or measures.** One line each; the full rule and its examples are in the
  `checks` skill's `references/` (`~/.config/agents/skills/checks/`):
  - fixtures and parsers start from a real capture, not from docs or the format as understood;
  - a checker of hand-written text or a command's output, and a setup script, fail loud; references anchor on content;
  - a hint is tied to the check it advises by a test in both directions;
  - a derived text is checked against its source, and its reviewers cite the source's lines;
  - a claim about tool behaviour or policy is probed before it lands;
  - an expected set comes from the source of truth, not a hand-kept list or a shape;
  - a value shown and looked up keeps a raw and a printable field;
  - benchmarks measure the query, not the fixture (`ANALYZE` first);
  - a name read from git or a remote is allowlisted before it lands in a command, in any language (`rules/shell.md`).
- **Before a PR:**
  - `/code-review medium` on the diff, `high` if risky, never `low`;
  - `/security-review` when auth, input handling, secrets or crypto changed;
  - `infra-reviewer` for infra diffs;
  - for code that runs privileged or shares a host namespace or mount (a `--privileged` test container,
    `--network host`, a bind-mounted host path), the review asks what it creates, removes or replaces on the host
    (`rules/shell.md`).
- **Action tiers: friction only where consent matters.** Every action falls in a tier, and the strictest rule that
  matches wins: a repo profile or project setting can tighten a tier, never loosen it.

  | Tier | Actions | Who, and the gate |
  |---|---|---|
  | 0 read | read, search, web research | anyone |
  | 1 write local | edit in an issue worktree, commit | `implementer` and main session; a hook keeps edits out of main checkouts |
  | 2 share draft | push (or force-push) the issue branch, open a draft PR, the issue's status comment, file an issue (a picked lesson) | main session: push and PR once "Ready to push" holds, the status comment from the start |
  | 3 land | merge, tag, release | main session for the `Merge: agent` classes after CI; otherwise the user (`permissions.ask`) |
  | 4 irreversible or outside | deploy, force-push to a default or maintenance branch, push to `main`, delete data, permissions, secrets, hooks, create a repo, publish outside the forge | the user, always |

  The `Merge: ask` cases are the tier 4 list. A brief's **Risk tier** is the highest tier the change itself touches:
  a docs fix is 3 (it only needs to land), a change to hooks, permissions or deploys is 4, so `Merge: ask`.
- **Usage limits are shared.** Agents run Sonnet or Haiku; `/code-review` and `codebase-memory*`, the session's
  model. Stay lean: delegate noisy output, `/compact` at breakpoints.
