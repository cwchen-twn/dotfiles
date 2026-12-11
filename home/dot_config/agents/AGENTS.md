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
- Git forges: GitHub (`gh`), GitLab (`glab`), self-hosted Gitea at git.chenantunez.com (`tea`).
- Gitea boards, one per owner (owner → project ID): `catopia` → Homelab (1), `cwchen-twn` → Workbench (2). Every new
  issue goes on its owner's board (git-flow §1). The Gitea API can't list projects, so the IDs live here; a new
  owner's board is one more entry. GitLab repos have no board: their issues carry no board entry.

## Shared skills

Skills live in ~/.config/agents/skills/<name>/SKILL.md and are symlinked into each agent's skills directory.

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
      auth, the agents' own rules, permissions or hooks, or deletes data or state that git can't restore, or when
      the user should see it working before it lands. Name the case; "to be safe" is not a reason.
  - Merge by yourself, once CI passes, only docs-only PRs (never to the agents' own rules), Renovate patch/minor PRs
    and PRs whose approved plan said `Merge: agent`. Merge any other PR, force-push or tag only when asked. "Once CI
    passes" means a background wait on CI is running (git-flow "Watch CI"); if none is, say you aren't watching.
  - Merges fast-forward. When `main` has moved, Gitea rebases on the server (`"Do":"rebase"`): never a local rebase
    and force-push.
- **Releases are a tag, and CI publishes them:** `make release version=X.Y.Z` tags `main`, and the tag's CI builds the
  image and the release page. Renovate opens the bump PR in the infra repo, and a human merges and deploys.
  Images that carry personal data go to a private org (`catopia`), and so does the repo that builds them: Gitea
  package visibility follows the owner, and a package links only to a repo of the same owner. Open code and shared
  tooling stay on `cwchen-twn`. Details in git-flow §4.
- **A new idea starts as a conversation, the repo comes second.** Start idea sessions in the workspace root
  `~/Documents/Gitea`, not inside a repo: `cd` and `EnterWorktree` only reach repos under the launch directory, and the
  idea may belong in an existing one. Such a session lists a repo's own skills under the repo's path
  (`<owner>/<repo>:openspec-propose`): call them by exactly that name, also while working in one of the repo's
  worktrees, which gets no skill names of its own (the files are the same). When it needs a new repo, agree on name,
  owner (`catopia` for personal data) and visibility. Then run
  `new-project <name> [description] [--owner <org>] --no-claude` (it always asks: it creates a repo on the forge).
  It generates the repo from the Gitea `project-template`, clones it to `~/Documents/Gitea/<owner>/<name>` and runs
  `make init`. Continue with the `kickoff` skill in the same session; it
  skips the questions already answered and hands off to `product-docs`. Run by hand without `--no-claude`, the script
  opens a new Claude session on `/kickoff` instead.
- **New apps or UI features start with the `product-docs` skill:** PRD → Mermaid flows and sitemap → HTML mockups
  reviewed live in the local browser before any code. Then an OpenSpec change (`/openspec-propose`) where the repo
  uses OpenSpec. The rest of the PRD follows one slice at a time:
  - When a change is archived (the last commit of its PR, git-flow "OpenSpec archive"), the next PRD slice gets its own
    `/openspec-propose`. A fresh session in the repo is fine: the PRD, the mockups and `openspec/specs/` are the
    context.
  - Approving the proposal is approving the plan: the issue brief is made from it.
  - The proposal's `tasks.md` ends with a `Merge:` line, decided while proposing and copied into the issue brief.
  - Repo guidance for OpenSpec goes in one of two places. What an artifact must contain (the `Merge:` line in
    `tasks.md`) goes in `openspec/config.yaml` under `rules.<artifact>`; its `context` is project data and can't
    change the skills' workflow. Which session does what (stop at the proposal, then `handoff`) goes in the repo's
    `CLAUDE.md`. Never edit the vendored `openspec-*` skills: `openspec update` regenerates them.
- **Stage handoffs: a stage ends the session, and the agent launches the next one.** A stage's end is the place to cut
  a context: the repo and the issue hold the state. At a stage end, run the `handoff` skill (it updates CLAUDE.md's
  status, files the next stage's issue as its brief and runs `claude-next <owner/repo | repo | path> <issue>`, which
  finds the checkout by its origin URL under `~/Documents/Gitea` and `~/Documents/Gitlab` and opens a tmux
  window) and stop. The next session works until its gate and waits for the user there:

  | Stage | Ends when | Next session's stop point (gate) |
  |---|---|---|
  | Kickoff and product docs | Mockups approved | The proposal is written and `/code-review`ed (handoff §2): the user reviews it |
  | OpenSpec proposal | The user approves the proposal | Ready to push (`Merge: ask`: the user merges; `Merge: agent`: after CI) |
  | Implementation | PR merged and the change archived | The next proposal (back to row 2) |

  The handoff waits for the stage's PR to merge. With `Merge: ask`, the stopped session's report asks the user to
  say `handoff` after merging. Small issues (a few lines, a docs fix) stay in one session.
- **App media (images, icons, video) goes through the `mint` skill:** prompts in `assets/manifest.yaml`,
  generated with `mint` (machines with the `mint` extra), outputs committed. Never call a provider directly:
  the backend behind `mint` changes when a subscription does.
- **The main session plans, reviews and decides; the `implementer` implements.** Once the user approves a plan:
  1. Put the plan in the issue body in the brief format (git-flow §1: Goal, Acceptance criteria, Risk tier,
     `Merge:` line, Steps), and create the issue's worktree.
  2. Post the issue's status comment, and edit it in place at each milestone (git-flow §1).
  3. Hand the `implementer` (Sonnet) the issue number, the worktree's absolute path and the issue body, and wait. It
     edits, runs the gate and commits; it never pushes or comments. The brief names no model for the Co-Authored-By
     line: the implementer ends its commits with its own session's.
  4. Review its diff and report: "Before a PR" below. Fix small findings yourself, or resume it with `SendMessage`.
     After a second `blocked`, take over.
  5. Push, and open the draft PR with its `## Lessons` (git-flow §1 step 3). When you report it, ask the user which
     lessons to keep, and file the picked ones as issues (git-flow §1, "Pick the lessons").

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
- **Reviewers of a derived text cite its source, not its lines.** A reviewer handed a rendered page, a diff or an
  extract cites that text's own line numbers, even when asked otherwise. Tag every line with its source
  (`[path:line]`), tell the reviewer to cite the tag and never the derived text's line number, and check each
  citation against the source when merging the findings.
- **Benchmarks measure the query, not the fixture.** A fixture that bulk-inserts into Postgres runs `ANALYZE` before
  its timings, as autovacuum would on a live database. Without statistics the numbers measure the missing statistics
  and hide the query's real problem.
- **Parsers start from a real response.** Before writing a parser for an external API, feed or page, fetch one real
  response (a throwaway script in `build/`) and build the fixture from its real field names, not from docs or a guess.
  When a copy and the primary source disagree (an aggregator and the company's own board), the primary source wins.
  The same holds for the fixtures a classifier or a renderer is tested against. A fixture for a layout nobody has
  captured yet is made by transforming a real capture (renaming in it, or rebuilding the layout on loop devices or in
  a VM and capturing that), never typed from an understanding of the format, and it is marked as a stand-in until a
  real capture replaces it. In cwchen-twn/catopia-disk#9 the hand-written stand-ins named a dm device's udisks object
  `block_devices/dm-1`, a path D-Bus can't hold (udisks escapes it to `dm_2d1`). They passed a classifier that failed
  open on every real LVM or LUKS machine, and the first real capture showed it.
- **Checks of hand-written text fail loud.** A checker or parser of a hand-written format (Markdown citations,
  tables, front matter) reports each line or item it cannot read as an error: a pattern that doesn't match never
  means "nothing to check". A reference into an editable file anchors on its content (a quoted excerpt), never on a
  position (a line number, an index): after an edit a shifted position still resolves to something, and the check
  passes. The makefile skill's "Checks of references" has the test that goes with both.
  The same holds for a check over a command's output: it also fails when the command fails or is missing, and empty
  output alone never means "nothing found" (cwchen-twn/catopia-disk#7: a loop-device leak sweep reading `losetup`
  would have passed when `losetup` itself failed).
- **A hint and the check it depends on are tied both ways.** A message that advises a command another component
  checks ("To use it: `cdisk format X`") follows that check, not a copy of it. Where the message's code can't import
  the check, it takes the check as a callback whose zero value shows no hint. A test ties the two over every fixture
  in both directions: a hint wherever the check accepts, and none wherever it refuses. A one-way test passes when
  every hint is gone. In cwchen-twn/catopia-disk#21 the first test checked only "no hint where format refuses";
  removing all hints (a mutation) passed it, while the two-way test fails on 6 disks.
- **A name read from git is untrusted once it lands in a command.** Git allows `;`, `$`, a backtick, `&`, `|` and
  quotes in ref names, and origin/HEAD and remote branch names come from the remote. A hook, skill or script that
  puts a ref name (branch, tag, origin/HEAD) or another value read from git or a remote into a command, one a shell
  runs or one the agent is told to run, allowlists it first (`^[A-Za-z0-9._/-]+$`) and falls back to a safe default.
  Pass it to a program as a single argument rather than building a command string from it. Example:
  `home/dot_claude/hooks/executable_main-worktree-guard.sh` (#231), where a default branch named `x;id$(id)` would
  have become part of the command its deny message tells the agent to run.
- **Probe a claim about tool behaviour or policy before it lands.** A claim about how a tool, the kernel or a runtime
  behaves, or about a distribution's or package archive's policy, from a design, a brief, a lesson or a reviewer, gets
  checked before it goes into docs or code: a probe (a throwaway command in `build/`) for behaviour, the primary source
  for policy (for Debian, UDD's lists and the bug page). A disproved claim is corrected in the doc, not followed. In
  cwchen-twn/catopia-disk#7 two review findings (uevents reach a privileged container only with `--network host`;
  `OPTIONS="last_rule"` confines udev) were each disproved by a 10-second probe, just before they went into the design
  as fact. In cwchen-twn/dotfiles#220, "the RC bug will autoremove net-tools from testing" came from a PR's lessons;
  UDD's key-packages list disproved it (key packages aren't autoremoved) before it became a rule.
- **A derived text is checked against its source.** A translation or a shortened variant drifts from what its source
  says (a dropped hedge, a number on the wrong thing). The gate pairs each derived line with its source line
  mechanically and fails loud when the pairing breaks, and a number the derived line carries and the source lacks
  fails it too. Meaning is left to a fresh-context reviewer, who reads the pairs for claims, scope and dropped hedges.
  A fix only brings the derived line back to its source. Example: `cwchen-twn/career`'s `scripts/jobscan/align.py`
  and the cv-redteam skill's "Translations" step.
- **An agent run unattended in CI on untrusted input** (`claude -p` in a workflow) follows the makefile skill's
  `references/ci-agents.md`: permission rules checked headlessly first, no network, only its own secret, a guard
  that allowlists exact paths, and named files and config for any tool that runs after it.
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
  A guard over shell text, a hook or fnmatch rules, allowlists the one form the agent is told to use and asks on
  everything else: a denylist of bad forms can't close every spelling. The push guard
  (`home/dot_claude/hooks/executable_push-guard.sh`, #249) started as a denylist, and two reviews found 10 bypasses
  (a second push after `;`, a quoted `git`, `pushd`, a backslash-newline, `@`, `push.default`); #247's fnmatch rules
  showed the same with a glued `-qf`, an abbreviated `--del` and `'*:*'`. A hook that exits non-zero or times out
  lets the call through, so a hook meant to fail toward ask sets an `EXIT` trap as well as an `ERR` trap (`set -u`
  on an empty array under bash 3.2 exits outside the `ERR` trap), and its timeout leaves room for its slowest path.
  An allow rule for a make target (`Bash(make release/snapshot*)`) allows whatever its command line makes make run:
  more goals, `SHELL=`, `x!=cmd`, `-f`. Before allowing one, follow the makefile skill's
  `references/allowed-targets.md` (a parse-time guard, values from the environment, ask rules for what runs first).
- **Markdown tables.** A `|` inside a cell, code span included, splits the cell (MD056). Escape it as `\|`
  (markdownlint accepts it; GFM renders `|`) or reword. Example: cwchen-twn/dotfiles#216, where a README table row
  held the usage string `<owner/repo | repo>`.
- **Markdown line length.** `make tidy` doesn't rewrap Markdown: `markdownlint-cli2 --fix` leaves MD013 (line length)
  alone. After an edit, rewrap a line that grew past the limit (120 columns) by hand before `make lint`. Example:
  cwchen-twn/dotfiles#227, where an AGENTS.md edit made a 168-column line.
- **Before a PR:**
  - `/code-review` on the diff;
  - `/security-review` when auth, input handling, secrets or crypto changed;
  - `infra-reviewer` for infra diffs;
  - for code that runs privileged or shares a host namespace or mount (a `--privileged` test container,
    `--network host`, `--pid host`, a bind-mounted host path), the review asks what it creates, removes or replaces
    on the host: a devtmpfs `/dev` there is the host's, as are `/sys`, loop devices and uevents. Prefer a mount (it
    stays in the container's namespace) over a file write. Example: the makefile skill's
    `references/privileged-containers.md`, where `ln -sf pts/ptmx /dev/ptmx` broke every new pty on the host.
- **Action tiers: friction only where consent matters.** Every action falls in a tier, and the strictest rule that
  matches wins: a repo profile or project setting can tighten a tier, never loosen it.

  | Tier | Actions | Who, and the gate |
  |---|---|---|
  | 0 read | read, search, web research | anyone |
  | 1 write local | edit in an issue worktree, commit | `implementer` and main session; a hook keeps edits out of main checkouts |
  | 2 share draft | push the issue branch, open a draft PR, the issue's status comment, file an issue (a picked lesson) | main session: push and PR once "Ready to push" holds, the status comment from the start |
  | 3 land | merge, tag, release | main session for the `Merge: agent` classes after CI; otherwise the user (`permissions.ask`) |
  | 4 irreversible or outside | deploy, force-push, push to `main`, delete data, permissions, secrets, hooks, create a repo, publish outside the forge | the user, always |

  The `Merge: ask` cases are the tier 4 list. A brief's **Risk tier** is the highest tier the change itself touches:
  a docs fix is 3 (it only needs to land), a change to hooks, permissions or deploys is 4, so `Merge: ask`.
- **Usage limits are shared.** Subagents run on Sonnet or Haiku. Keep the main context lean: delegate noisy output and
  `/compact` at natural breakpoints, rather than relying on a huge context.
