# A derived text is checked against its source

A translation or a shortened variant drifts from what its source says (a dropped hedge, a number on the wrong
thing). The gate pairs each derived line with its source line mechanically and fails loud when the pairing breaks,
and a number the derived line carries and the source lacks fails it too. Meaning is left to a fresh-context reviewer,
who reads the pairs for claims, scope and dropped hedges. A fix only brings the derived line back to its source.
Example: `cwchen-twn/career`'s `scripts/jobscan/align.py` and the cv-redteam skill's "Translations" step.

**Reviewers of a derived text cite its source, not its lines.** A reviewer handed a rendered page, a diff or an
extract cites that text's own line numbers, even when asked otherwise. Tag every line with its source
(`[path:line]`), tell the reviewer to cite the tag and never the derived text's line number, and check each
citation against the source when merging the findings.

**A fix to a proposal or spec is propagated to every artifact.** A proposal states each rule in several places (design
decisions, probe facts, risks, tasks, specs), and each one is a derived copy of the rule. After a fix, grep every
artifact for the rule's old wording and numbers before committing, and fix every hit. Example:
cwchen-twn/catopia-disk#32, where four of six `/code-review` fix rounds found only leftovers: a bound or exception
fixed in one design decision and still stated the old way in the probe facts, the risks, a task or a spec.
