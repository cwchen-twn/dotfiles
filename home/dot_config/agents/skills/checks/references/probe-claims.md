# Probe a claim about tool behaviour or policy before it lands

A claim about how a tool, the kernel or a runtime behaves, or about a distribution's or package archive's policy,
from a design, a brief, a lesson or a reviewer, gets checked before it goes into docs or code: a probe (a throwaway
command in `build/`) for behaviour, the primary source for policy (for Debian, UDD's lists and the bug page). A
disproved claim is corrected in the doc, not followed. In cwchen-twn/catopia-disk#7 two review findings (uevents
reach a privileged container only with `--network host`; `OPTIONS="last_rule"` confines udev) were each disproved by
a 10-second probe, just before they went into the design as fact. In cwchen-twn/dotfiles#220, "the RC bug will
autoremove net-tools from testing" came from a PR's lessons; UDD's key-packages list disproved it (key packages
aren't autoremoved) before it became a rule.

A script that runs inside a VM or container and selects devices (`lsblk`, udev properties) has its selection probed
against the real guest before a long run. In cwchen-twn/catopia-disk#19 a finder picked the second disk by an empty
`TRAN`, a guess: `lsblk` reports `TRAN=virtio`. It cost one 15-minute VM run, where a 10-second probe would have
shown it.

A probe of a target that a hook runs goes through that hook, not a direct call. In cwchen-twn/dotfiles#280 the
implementer probed `make audit/push` directly and it refused; run through a real pre-commit 4.7 pre-push hook, a
modified tracked file was stashed first and the push passed, which the direct probe could not show.

A probe of a CLI that talks to a service runs with `HOME` and every `XDG_*_HOME` (`CONFIG`, `DATA`, `CACHE`,
`STATE`) pointed into `build/`, so it can't read or change the user's real config, data and session: a session that
exports them keeps them on the real dirs when only `HOME` moves. In cwchen-twn/catopia-disk#15 `bw --version` and
`bw get item` wrote `~/.config/Bitwarden CLI/data.json` and fetched config from the service. Report any file a probe
wrote outside the worktree by what it holds, never as "empty" unseen. A mise probe also moves mise's own
`MISE_*_DIR`s and runs from a cwd in the scratch dir: git-flow's `references/brief.md`, "Check the risky step before
the hand-off" (#357, #363).

A probe's own check runs first on a known positive (a file that must match) and a known negative: a check that can
never match reports "not found" for everything, and the probe then "proves" the claim. In cwchen-twn/dotfiles#256
the probe wrote Go files with Write and Edit and reported "the escape survived", but the files held the raw NBSP and
ZWJ bytes (`od -c`: `302 240`, `342 200 215`). Its checks could never match: `grep -P '\xc2\xa0'` reads `\xc2` as a
code point in a UTF-8 locale, and its "literal escape" pattern was itself typed as an escape and expanded.

A probe run in a Claude Code Bash call checks bytes with `LC_ALL=C command grep`, not `grep`: the session's `grep` is a
shell function whose `-P` path ignores `LC_ALL=C` (`rules/shell.md`, #276).

A probe method a brief prescribes is itself a claim about the tool, and is checked like one. Issue #286 said to
probe #283's Renovate regex manager "with Renovate's JS regex engine (`node -e`)", but the regex manager runs RE2
(node-re2, per Renovate's regex manager docs), not native JS `RegExp`. Native JS rejected PoliciaAPI's
`(?m)^pnpm = …` matchString with "Invalid group", and the probe had to turn the inline flag into the `m` flag to run
at all (PR #289, "Testing done").

A brief's claim about what the current code does ("X already does Y") is a claim like any other: one grep of the code
settles it before the hand-off. The #263 brief said `templates/rust.mk` already ran `cargo fmt --all --check` in
`rust/lint` and told the change to move only the docs; the check ran only in `rust/audit`. The contract table had been
changed to match the claim when `/code-review` caught it (fixed in e4c53a7, PR #291).

A fix a brief suggests is a claim about the tool too, probed in every target shell or parser before it lands. The
cwchen-twn/catopia-disk#60 brief said escaping `\` inside single quotes "works in both" fish and POSIX shells, but
bash and dash keep `'\\'` as two backslashes and fish reads it as one, so the quoted word named a different file. The
probe the brief also asked for caught it; the fix writes `\\` and `\'` outside the quotes (catopia-disk
6eca162, PR #71).

A plan's claim that a gate, hook or CI step already covers a case is grepped in the Makefile, `scripts/` and CI before
the plan relies on it. The drafted plan of #378 offered to drop a Bash guard and rely on "make audit's clean-tree
check": nothing in the Makefile, `scripts/` or CI runs `git status --porcelain` or `git diff --exit-code`, so the
guard would have gone with nothing behind it (PR #382, #385).

A matcher check names the glob dialect it follows, and is probed on real input. git's `:(glob)` pathspec has no `{a,b}`
brace expansion, which Claude's `paths:` globs do. The dead `paths:` check of agents-doctor was tested with fixtures
written from the expected shapes and passed; only the run on real roots showed 13 false DRIFTs for brace entries
(cwchen-twn/dotfiles#288, PR #300).

A probe plan names what the probe itself needs authorised (credentials, a password prompt, root, a device) and who
supplies it, besides the risk of its effect. In cwchen-twn/catopia-disk#37 a plan to probe polkit behaviour on a loop
device named the effect's risk, but setting the probe up (`udisksctl loop-setup`) itself needs an admin password, so it
couldn't run unattended.

A lint probe on a test file checks that the linter counted the file. The repo's markdownlint-cli2 config has `globs:`
and `gitignore: true`, so a test file under the gitignored `build/` is dropped from the run: with the repo config the
probe printed "Linting: 60 files" (the repo's own files, not the test file) and "Summary: 0 issues in 0 files", a
pass that checked nothing. Run it from a directory holding a copy of the config without its `globs:` section
(`sed "/^globs:/,\$d"`), next to a known-bad file as the positive: it printed "Linting: 1 file", and the bad file
reported MD018 and MD012. Read "Linting: N files" before reading a pass as a result (PR #311, #306).

A probe of a call made once or N times runs at the design's maximum N, not only at 1 or 2. In
cwchen-twn/catopia-disk#43 an MBR probe with two partitions missed that udisks makes the 4th partition extended unless
`'partition-type': <'primary'>` is given.
