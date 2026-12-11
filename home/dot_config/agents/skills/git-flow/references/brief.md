# The issue body is the brief

Moved from §1 of SKILL.md (step 1, "Issue").

   | Section | Content |
   |---|---|
   | `## Description` | The problem or need, and why it matters now |
   | `## Plan` | The approved plan, verbatim, in the brief format: Goal, Acceptance criteria, Risk tier, `Merge:` line, Steps |
   | `## Details` | Specifics, affected files and environments |
   | `## Challenge` | Risks, manual steps, open questions |
   | `## Reference` | Related issues, PRs/MRs, docs, links |

   **The issue body is the brief.** Once the user approves a plan, it goes into `## Plan` as written (edit the issue
   if it was filed earlier). The user reads it on the board, and the `implementer` gets the same text, so there is
   one version of the plan. A step that adds a check, guard or hook names where it goes and the targets or paths it
   must stay out of (a key check for `host/bootstrap`, not `host/apply`, which needs no key). A brief that proposes
   config values (a Git profile, a tool's settings) marks which ones it checked against the repo and which are
   defaults: in hispydevelopteam/PoliciaAPI#181 the default `auto-merge: docs,deps-minor,planned` was proposed, but
   the repo's `docs/renovate.md` keeps Renovate merges manual, so `deps-minor` had to go.

   **Check the risky step before the hand-off.** A brief whose first step fails sends the implementer back as
   `blocked`. Before writing it:

- a new tool or package pin installs: `mise install` it in a scratch dir (mise's npm backend refuses a package
     when a transitive dependency lost its provenance, `trustPolicy=no-downgrade`);
- a command line the brief prescribes is the one you ran, with its exact flags (a fresh `--user-data-dir` hangs
     headless Brave, for example);
- a step that relies on a tool being present in a CI workflow names the file and line that installs it
     (`install_args:` of the mise action, a setup step), read in the workflow, not assumed from `mise.toml`: an
     `install_args: python node` installs only those two (cwchen-twn/career#34).

**A slice of more than about 10 tasks goes to the implementer in rounds by task group from the start,** named in the
brief's Steps (pure packages, then a command, then its e2e). One round per session turn, with `/code-review` on each
round's commit range (`review-range.md`) before the next. In cwchen-twn/catopia-disk#15 round 1 got all 30 tasks and
ran out of context halfway, and the fresh brief per round that followed worked well. Example: cwchen-twn/dotfiles#271.
