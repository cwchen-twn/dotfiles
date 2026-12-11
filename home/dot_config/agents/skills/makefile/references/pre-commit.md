# pre-commit: catching a repo up, excludes, and what `--all-files` scans

Three things to settle before a gate relies on `pre-commit run --all-files`. Example for all three:
hispydevelopteam/PoliciaAPI!312 (#186).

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
