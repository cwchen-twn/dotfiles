---
name: checks
description: Rules for writing anything that checks, tests or measures something. Real fixtures and parsers, checks and setup scripts that fail loud, hints tied to the check they advise, derived text checked against its source, probing a claim before it lands, benchmarks that measure the query. Use when writing or changing a test, a fixture, a parser, a validator, a linter, a guard, a hook check, a setup script that seeds a test database or writes its config, a benchmark or a reviewer prompt, a script that rewrites a doc, a fix to a proposal or spec, and when a brief or a lesson makes a claim about how a tool behaves.
---

# Checks: tests, fixtures, parsers, guards, benchmarks

AGENTS.md lists these as one-line principles. Each one has its full rule and its examples in a reference here. Read
the ones that match the work before writing the check:

| Writing | Read |
|---|---|
| a parser (a TOML decoder's exact keys too), a classifier, a renderer, or the fixtures they are tested against | [real-fixtures.md](references/real-fixtures.md) |
| a script that rewrites a doc, a checker of hand-written text, a reference into an editable file, a check over a command's output, a test that injects a bad value into good output, a commit-scanning gate hook, a setup script (throwaway database, seed rows, config) | [fail-loud.md](references/fail-loud.md) |
| a check that walks a hand-kept list, or must skip what a generator wrote | [expected-set.md](references/expected-set.md) |
| a value shown to a person and also used as a lookup key | [raw-and-display.md](references/raw-and-display.md) |
| a message that advises a command another component checks | [tied-both-ways.md](references/tied-both-ways.md) |
| a translation or shortened variant, text moved into other files, a reviewer prompt over a derived text, a fix to a proposal or spec, a rule citing a test as its example | [derived-text.md](references/derived-text.md) |
| a design, brief, lesson or review finding that claims how a tool or a policy behaves or what the current code does, a fix a brief suggests, a plan's claim that a gate already covers a case, a probe method a brief prescribes, a probe of a call made N times, a probe of a service CLI, a device finder run in a guest | [probe-claims.md](references/probe-claims.md) |
| a guard or hook that parses shell text, an exemption inside it, after a review finding in it is fixed | [guards.md](references/guards.md) |
| a hook that parses the command string, its input cap, its work per finding, a test padded up to a cap | [hook-input-caps.md](references/hook-input-caps.md) |
| a tool that reports on repos or projects and must never edit or run them (a doctor, an auditor, an inventory) | [report-only.md](references/report-only.md) |
| a benchmark or a fixture that bulk-inserts into Postgres | [benchmarks.md](references/benchmarks.md) |
| a changed web page, before handing back (headless load of the repo's server) | [web-page-load.md](references/web-page-load.md) |
