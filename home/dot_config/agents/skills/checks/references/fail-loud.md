# Checks and setup scripts fail loud

A checker or parser of a hand-written format (Markdown citations, tables, front matter) reports each line or item it
cannot read as an error: a pattern that doesn't match never means "nothing to check". A reference into an editable
file anchors on its content (a quoted excerpt), never on a position (a line number, an index): after an edit a
shifted position still resolves to something, and the check passes. The makefile skill's `references/recipe-patterns.md`
("Checks of references") has the test that goes with both.

The same holds for a check over a command's output: it also fails when the command fails or is missing, and empty
output alone never means "nothing found" (cwchen-twn/catopia-disk#7: a loop-device leak sweep reading `losetup`
would have passed when `losetup` itself failed).

A test that injects a bad value into good output first asserts that the untouched output passes the same check: else
the refusal it expects may come from something else. In cwchen-twn/catopia-disk#41 a test injected a real path into
scrubbed output and passed only because the scrubbed output was already refused (a link left in a device's
`Symlinks`), which hid both that permanent refusal and a broken detection of the copy. `/code-review` found it, and
clean-baseline asserts now precede the injected copies (catopia-disk 27626ee, PR #67).

A checker that cannot read an input reports it once, names the file and line, and skips comparing that input: one
unreadable line must not cascade into a flood of "pattern not found" errors that bury the cause. Example:
`scripts/check-rules-index.sh` (#270), where a rule file with a broken `paths:` item is reported once and left out
of the comparison with the index.

A gate's hooks show Passed or Failed, never Skipped: a hook that scans commits rather than files (`gitleaks git
--log-opts=origin/main..HEAD`) is skipped ("(no files to check)") whenever nothing is staged, which is every gate
run, so the branch's secret scan never ran while the gate passed. Such a hook sets `always_run: true` and
`pass_filenames: false`. Example: hispydevelopteam/PoliciaAPI!316 (#190).

A script that rewrites a doc asserts what it replaces: the search text is non-empty and occurs the expected number
of times, and the file's line count changed as expected. Python's `str.replace` with an empty search string inserts
the replacement between every character: in cwchen-twn/catopia-disk#32 a slice computed from two `index()` calls came
out empty and filled `docs/product/flows.md` with 332,000 lines, and markdownlint then died with a stack overflow
instead of reporting it.

A setup script (one that brings up a throwaway database, seeds rows, writes a config) fails loud too:

- A write that must hit a row checks that it did: `UPDATE ... WHERE` of a seeded row succeeds with zero rows, so the
  script reports success while the login it set up stays broken. Under `psql` with `ON_ERROR_STOP`,
  `UPDATE ... RETURNING id \gset` turns zero rows into an error ("no rows returned for \gset").
- A script that keeps or writes a config for a throwaway target checks the config names that target, and refuses
  otherwise. It backs up the old file to a gitignored path before a forced overwrite, and refuses a reused resource
  (a container) whose port or password differs from the requested ones.

Example: hispydevelopteam/PoliciaAPI!315 (#189), where `local-db.sh` kept any existing `hisag.toml`, so the tests
could have run against the real database the main checkout's config named; `/code-review` caught it.
