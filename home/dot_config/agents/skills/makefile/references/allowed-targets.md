# Make targets a permission rule allows

A wildcard allow rule for a make target (`Bash(make release/snapshot*)`) allows whatever the rest of the command
line makes `make` do. In hispydevelopteam/his_internacion!596, three review rounds each found a new route, and each
was confirmed by a probe:

- **More goals.** `make release/snapshot flyway/migrate` runs both.
- **Variables that change the shell.** Command-line `SHELL=`, `.SHELLFLAGS=`, `BASH_ENV=`, `PATH=` and `MAKEFLAGS=`
  reach the recipe.
- **`$(var)` in a recipe.** Make pastes the value into the shell command, even in a recipe's comment lines, so a value
  with a quote or a newline runs as shell.
- **Recursive values.** `summary='$(shell …)'` is expanded when make exports it to the recipe.
- **Assignments that run before the Makefile.** `x!=cmd` and `x:=$(shell …)` run while make reads its command line.
- **Flags.** `-f other.mk` makes make read another makefile. A flag can be hidden from the
  `make release/snapshot* -*` ask rule: `"-f"`, a tab before it, `{-f,x.mk}` (bash brace expansion), `\-f`.

## The guard

Put it at the top of the Makefile, at parse time, so it stops make before any recipe runs. It applies only when the
allowed target is one of the goals:

```make
# release/snapshot runs unasked (.claude/settings.json allow rule), so it runs alone and takes only its own
# variables: another goal, or a command-line SHELL=, BASH_ENV=, PATH= or MAKEFLAGS=, would run any command under it.
ifneq ($(filter release/snapshot,$(MAKECMDGOALS)),)
ifneq ($(filter-out release/snapshot,$(MAKECMDGOALS)),)
$(error release/snapshot runs alone, not with $(filter-out release/snapshot,$(MAKECMDGOALS)))
endif
release_snapshot_cli := $(foreach v,$(.VARIABLES),$(if $(filter command line,$(origin $v)),$v))
ifneq ($(filter-out version summary commit confirm,$(release_snapshot_cli)),)
$(error release/snapshot takes only version= summary= commit= confirm=, not \
    $(filter-out version summary commit confirm,$(release_snapshot_cli)))
endif
# make expands a value such as $(shell ...) when it exports it to the recipe: refuse any $ before that.
$(foreach v,version summary commit confirm,$(if $(findstring $$,$(value $v)),\
    $(error release/snapshot: $v must not contain $$)))
endif
```

- **One goal:** `MAKECMDGOALS` holds only the allowed target.
- **An allowlist of variable names:** every command-line variable must be one the target takes. That leaves out
  `SHELL`, `BASH_ENV`, `PATH` and `MAKEFLAGS`.
- **No `$` in their values:** checked with `$(value …)`, which doesn't expand.

The recipe reads the values from the environment, where make puts command-line variables, never as `$(var)`. It
passes them to a script (recipe lines start with a tab in the Makefile; spaces here):

```make
release/snapshot:
    VERSION="$${version-}" SUMMARY="$${summary-}" COMMIT="$${commit:-HEAD}" CONFIRM="$${confirm-}" \
        bash ./scripts/release-snapshot.sh
```

## The ask rules

Some things run before the guard can: flags, and assignments make evaluates as it reads its command line. Ask rules
in the repo's `.claude/settings.json` cover them, next to the allow rule:

```json
"allow": ["Bash(make release/snapshot*)"],
"ask": [
  "Bash(make release/snapshot* -*)",
  "Bash(make release/snapshot*\t-*)",
  "Bash(make release/snapshot*\"-*)",
  "Bash(make release/snapshot*'-*)",
  "Bash(make release/snapshot*$*)",
  "Bash(make release/snapshot*`*)",
  "Bash(make release/snapshot*!=*)",
  "Bash(make release/snapshot*{*)"
]
```

A flag (a space, a tab or a quote before the `-`), `$` and a backtick (`x:=$(shell …)`, a command substitution), `!=`,
and `{` (brace expansion) each ask. Probe them before they land, as AGENTS.md "Permission rules for a flag match it
anywhere" says: the prescribed forms pass, and every bypass form above asks.

## The limit

An fnmatch denylist can't close every form bash accepts: `make release/snapshot \-f x.mk` reaches make as `-f` and
matches none of the rules above. Each new rule leaves another spelling. So allow a target this way only when the user
accepts its worst case: a snapshot tag that deploys staging, say, not a production deploy or a migration.
