# Checks of hand-written text fail loud

A checker or parser of a hand-written format (Markdown citations, tables, front matter) reports each line or item it
cannot read as an error: a pattern that doesn't match never means "nothing to check". A reference into an editable
file anchors on its content (a quoted excerpt), never on a position (a line number, an index): after an edit a
shifted position still resolves to something, and the check passes. The makefile skill's `references/recipe-patterns.md`
("Checks of references") has the test that goes with both.

The same holds for a check over a command's output: it also fails when the command fails or is missing, and empty
output alone never means "nothing found" (cwchen-twn/catopia-disk#7: a loop-device leak sweep reading `losetup`
would have passed when `losetup` itself failed).
