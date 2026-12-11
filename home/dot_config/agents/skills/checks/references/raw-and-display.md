# A value used for display and for a lookup keeps two fields

A value shown to a person and also used as a key (a file name, an ID, a path) gets two fields from the start: the raw
one for lookups and comparisons, the printable one for output only. Sanitising the one field changes what the lookup
sees, and a fix that makes the output safe can open a hole in the check. Example: cwchen-twn/catopia-disk#15, where
making the ISO file name printable (control characters replaced with U+FFFD) changed the name looked up in
`SHA256SUMS`. A file with a non-breaking space in its name missed its line and was written unchecked, and a line for
`a�.iso` vouched for `a\x1b.iso`.
