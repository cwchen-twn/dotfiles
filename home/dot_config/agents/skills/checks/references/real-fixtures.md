# Parsers and fixtures start from a real capture

**Parsers start from a real response.** Before writing a parser for an external API, feed or page, fetch one real
response (a throwaway script in `build/`) and build the fixture from its real field names, not from docs or a guess.
When a copy and the primary source disagree (an aggregator and the company's own board), the primary source wins.
The same holds for the fixtures a classifier or a renderer is tested against. A fixture for a layout nobody has
captured yet is made by transforming a real capture (renaming in it, or rebuilding the layout on loop devices or in
a VM and capturing that), never typed from an understanding of the format, and it is marked as a stand-in until a
real capture replaces it. In cwchen-twn/catopia-disk#9 the hand-written stand-ins named a dm device's udisks object
`block_devices/dm-1`, a path D-Bus can't hold (udisks escapes it to `dm_2d1`). They passed a classifier that failed
open on every real LVM or LUKS machine, and the first real capture showed it.
