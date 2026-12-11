# pre-commit: catching a repo up, excludes, and what `--all-files` scans

Three things to settle before a gate relies on `pre-commit run --all-files`. Example for all three:
hispydevelopteam/PoliciaAPI!312 (#186). Two more, on what the hooks run, are at the end.

- **Fixers need repeated passes.** A catch-up run repeats until a pass changes nothing (or `make tidy` runs the
  fixers twice). The fixes land in a formatting-only commit, apart from the feature work. In !312 pycln removed
  `typing.Optional` from a file only on the second pass, after pyupgrade had rewritten its last use
  (`Optional[X]` to `X | None`); "fix once, then commit" would have committed a file the next run changes.
- **Vendored and frozen trees are excluded from whitespace and format hooks.** A vendored upstream chart must stay
  byte-identical for re-vendoring, and an archived record (`openspec/changes/archive/`) is frozen. Set `exclude:` on
  every hook that rewrites or rejects that content: the whitespace, end-of-file and format hooks, and `check-yaml`
  for a chart's `{{ }}` templates. Never at the top level: that also hides the paths from detect-private-key and
  gitleaks. A YAML anchor keeps the pattern in one place:

  ```yaml
  - id: trailing-whitespace
    exclude: &vendored ^(charts/zammad/|openspec/changes/archive/)
  - id: end-of-file-fixer
    exclude: *vendored
  ```

- **`--all-files` doesn't widen every hook.** Read each hook's `entry` and `pass_filenames` in its repo's
  `.pre-commit-hooks.yaml` first. The upstream gitleaks hook runs `gitleaks protect --staged` with
  `pass_filenames: false`: in a pre-push gate the index is empty, so it scanned nothing while the gate claimed to
  check secrets. !312 adds a manual-stage alias, `gitleaks git --log-opts=origin/main..HEAD`, and a probe showed it
  fails on a fake key committed on the branch. Probe any such alias the same way before relying on it.

- **A hook that scans commits, not files, is never Skipped.** `gitleaks git --log-opts=origin/main..HEAD` has no files
  to pass, so pre-commit prints "(no files to check) Skipped" whenever nothing is staged, which is every gate run:
  the gate passed while the branch's secret scan never ran. Set `always_run: true` and `pass_filenames: false` on it,
  and read the gate's output for Passed or Failed on every hook. Example: hispydevelopteam/PoliciaAPI!316 (#190). The
  checks skill's `references/fail-loud.md` has the principle.
- **The pre-push hook runs `make audit/push`, not `make audit`.** The gate checks the working tree (lint, build), not
  the commits being pushed. The `templates/Makefile.base` target `audit/push` refuses an untracked file or a dirty
  tree (`git status --porcelain --untracked-files=all`; ignored files don't count), and a push whose commit is not
  HEAD (`git push origin other`), then runs `make audit`. Probed with pre-commit 4.7 (#280):
  - it stashes unstaged changes to tracked files before pre-push hooks too, so the gate sees the committed version
    of those; the dirty-tree refusal fires on a direct `make audit/push`, the untracked one under the hook as well;
  - it exports the pushed sha as `PRE_COMMIT_TO_REF`, unset only on the first push to an empty remote, where the
    HEAD check can't run;
  - it exports only the first ref of a push, so `git push origin main other` checks `main` and sends `other`
    unchecked. Push one branch per call, as git-flow does.

  Example: PoliciaAPI!316.
- **A tool pinned in `mise.toml` and in CI gets the same Renovate datasource and depName on both pins.** With
  only the CI pin's `# renovate: datasource=pypi depName=pre-commit` comment, Renovate bumps CI alone and it drifts
  from the local gate. A repo that doesn't enable the `mise` manager adds a regex one for the `mise.toml` line:

  ```json
  {"customType": "regex", "managerFilePatterns": ["/^mise\\.toml$/"],
   "matchStrings": ["\\npre-commit = \"(?<currentValue>[^\"]+)\""],
   "datasourceTemplate": "pypi", "depNameTemplate": "pre-commit"}
  ```

  Check it by running each pin's matchString in Node over its own file and comparing depName, datasource and
  currentValue across the files. Renovate runs RE2, matching per file: `^` and `$` anchor the whole file unless the
  pattern sets `(?m)`, which native JS rejects inline ("Invalid group"), so the probe turns it into the `m` flag.
  Example: hispydevelopteam/PoliciaAPI!317 (#193), where `/code-review` caught a `mise.toml` pin with no manager.
