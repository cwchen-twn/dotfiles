# The issue body is the brief

Moved from §1 of SKILL.md (step 1, "Issue").

   | Section | Content |
   |---|---|
   | `## Description` | The problem or need, and why it matters now |
   | `## Plan` | The approved plan, verbatim, in the brief format: Goal, Acceptance criteria, Risk tier, `Merge:` line, Steps |
   | `## Details` | Specifics, affected files and environments |
   | `## Challenge` | Risks, manual steps, open questions |
   | `## Reference` | Related issues, PRs/MRs, docs, links |

   **The issue body is the brief.** Once the user approves a plan, it goes into `## Plan` as written (edit the issue if
   it was filed earlier). The user reads it on the board, and the `implementer` gets the same text, so there is one
   version of the plan. Edit one section of a body (issue, PR or comment) with `devflow body issue|pr <n>
   --section "## X" --from FILE`, never a text replace of a fetched body: it keeps every other byte and refuses a stale
   write (a comment has no server-side guard, only a re-read just before the write). It refuses to add, change or drop a
   `Merge:` line, which is the user's decision: an approved plan's first `Merge:` line goes in with `tea issues edit <n>
   --description-file`. A step that adds a check, guard or hook names where it goes and the targets or paths it must
   stay out of (a key check for `host/bootstrap`, not `host/apply`, which needs no key). A brief that proposes config
   values (a Git profile, a tool's settings) marks which ones it checked against the repo and which are defaults: in
   hispydevelopteam/PoliciaAPI#181 the default `auto-merge: docs,deps-minor,planned` was proposed, but the repo's
   `docs/renovate.md` keeps Renovate merges manual, so `deps-minor` had to go.

   **Check the risky step before the hand-off.** A brief whose first step fails sends the implementer back as
   `blocked`. Before writing it:

- a new tool or package pin installs: `mise install` it in a scratch dir (mise's npm backend refuses a package
     when a transitive dependency lost its provenance, `trustPolicy=no-downgrade`). The probe sets `MISE_DATA_DIR`,
     `MISE_CACHE_DIR`, `MISE_STATE_DIR` and `MISE_CONFIG_DIR` under the scratch dir: a scratch `HOME` alone doesn't
     isolate mise, because the Claude Code sessions here export `XDG_DATA_HOME`, `XDG_CACHE_HOME` and
     `XDG_CONFIG_HOME` as absolute paths. It also runs with its cwd in the scratch dir: mise loads the
     `.config/mise/config.toml` and `mise.toml` of every parent of the cwd, so from under `$HOME` it reads the real
     global config as a project one, whatever `MISE_GLOBAL_CONFIG_FILE` says (#363). A probe that runs another mise
     binary than the machine's needs it most, as its state format can differ: in #357 CI's mise 2026.12.6, with only
     data and cache isolated, ran `mise trust` and rewrote `~/.local/state/mise/trusted-configs` with 64-hex keys,
     which the machine's 2026.11.8 can't read, so four repos lost their trust;
- a command line the brief prescribes is the one you ran, with its exact flags (a fresh `--user-data-dir` hangs
     headless Brave, for example);
- a step that relies on a tool being present in a CI workflow names the file and line that installs it
     (`install_args:` of the mise action, a setup step), read in the workflow, not assumed from `mise.toml`: an
     `install_args: python node` installs only those two (cwchen-twn/career#34);
- a claim that a tool manages or reads a file (a Renovate manager, a linter's include list) is checked against the
     repo's config: hispydevelopteam/hisag#191's brief said Renovate's mise manager read `mise.toml`, but mise
     wasn't in `enabledManagers` (hispydevelopteam/PoliciaAPI!318);
- a chezmoi source file name the brief prescribes has its attribute prefixes (`modify_`, `run_onchange_`,
     `private_`, …) and its `.tmpl` suffix checked against the chezmoi docs (Context7, at the version `mise.toml`
     pins): #317's brief prescribed `modify_private_profile.tmpl`, but a modify template must not have a `.tmpl`
     extension, since the `chezmoi:modify-template` marker makes it one (caught before the hand-off, PR #318).

**A slice of more than about 10 tasks goes to the implementer in rounds by task group from the start,** named in the
brief's Steps (pure packages, then a command, then its e2e). One round per session turn, with `/code-review` on each
round's commit range before the next, at the level `review-range.md` gives that round. In cwchen-twn/catopia-disk#15
round 1 got all 30 tasks and ran out of context halfway, and the fresh brief per round that followed worked well.
Example: cwchen-twn/dotfiles#271.

**Check the brief against the remote before planning.** Run `git fetch origin` and compare the brief's claims with
`origin/<target>`, not the local checkout: a stale checkout makes a brief describe work that has already landed. In
hispydevelopteam/his_internacion#405 the checkout was 12 commits behind, and #404 had already landed most of it. When
part of the brief has landed, say so and shrink the scope. A stale main checkout can also load an outdated repo skill
(`.claude/skills/*`) that outranks git-flow; the user decides whether to fast-forward it (his_internacion!598).

**Name the area's rule files under Steps, as "read first".** List the rule files whose `paths:` match the files the
steps touch: the shared ones from `~/.config/agents/RULES.md`, which indexes only those, and the repo's own from the
`paths:` front matter of each `.claude/rules/*.md`, read directly. A rule loads
only when its session reads or edits a matching file, so an implementer, or a session editing through a shell
command, may never load it. In cwchen-twn/career#46 the CI agent limits of `make week/evaluate` weren't loaded by a
Makefile edit until the review added `Makefile` to the rule's `paths:`.

**A brief or lesson that quotes a tool's output pastes the line as printed,** verbatim in a code span or block, with
the command that printed it, never a paraphrase. #314's brief said markdownlint-cli2 on a file under `build/` "reports
0 files"; rerun, it printed `Linting: 60 files` (the repo's own, the test file dropped) and
`Summary: 0 issues in 0 files`, whose 0 counts the files with issues (PR #319).

**A lesson filed against a budgeted file comes with room for it.** The budgets are in the README's "Agent config
layers". Before filing, check the file's slack with `wc -c <file>` against its budget. When the lesson doesn't fit, the
issue names what moves out, into a skill reference or a new path-scoped rule, and doesn't say "compress the text around
it": compressing again and again wears down the bullets other lessons wrote. Example: #305, where `implementer.md`
(8184 of 8192 bytes) and `rules/shell.md` (4069 of 4096) moved self-contained bullets to linked references: one
from `implementer.md`, three from `shell.md` to reach 500 bytes of slack.

A bullet moved out of an auto-loaded file (an agent definition, a path-scoped rule) leaves a pointer its reader can
follow: the reference's absolute path (`~/.config/agents/skills/<skill>/references/<file>.md`), because the
implementer has no Skill tool and a skill triggers only on its own kind of work, and the warning that must be seen
when that file loads stays in place. Example: the three pointers of PR #311, fixed in d6c05c0 (the `shell.md` one had
dropped the host-`/dev` warning that AGENTS.md sends reviewers to).

**A commit cited in an issue, lesson or doc is the hash on the target branch, not the PR branch's.** The server-side
rebase merge (`"Do":"rebase"`) gives each commit a new hash, so the one in the PR's notes is on no branch of origin and
a reader can't open it or review its range. Check each cited hash with `git branch -r --contains <hash>` (or `git
cherry`), and replace one from before a rebase with the hash on `origin/main`, matched by subject. Example: #295's brief
cited `c4d09ee` from PR #293; the merge had made it `8a9e1a6`, which `/code-review` caught in PR #304 (fixed on
`main` in e52f51f, whose PR-branch hash 2af5950 is on no branch either).
