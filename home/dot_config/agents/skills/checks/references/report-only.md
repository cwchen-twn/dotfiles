# A report-only tool never runs the code it inspects

A tool that reports on a repo and "never edits" must also never execute what it reads: a build tool's dry run or
introspection mode usually runs the project's own code. Read the files statically (parse the Makefile, the lockfile,
the manifest), or declare the tool as executing and treat its targets as untrusted.

Example: cwchen-twn/dotfiles#294 (agents-doctor). Its first version read each repo's Makefile targets with
`make -pRrq :`. That runs every `$(shell ...)`, remakes included makefiles even under `-q`, and reads an `-include
.env` of secrets into memory, so a tool that never edits executed each repo's code. The fix was a static parse of the
targets. The same trap applies to `npm ls`, `pip show` on an editable install, `cargo metadata` with build scripts,
and similar tools.
