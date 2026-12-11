# Probe a claim about tool behaviour or policy before it lands

A claim about how a tool, the kernel or a runtime behaves, or about a distribution's or package archive's policy,
from a design, a brief, a lesson or a reviewer, gets checked before it goes into docs or code: a probe (a throwaway
command in `build/`) for behaviour, the primary source for policy (for Debian, UDD's lists and the bug page). A
disproved claim is corrected in the doc, not followed. In cwchen-twn/catopia-disk#7 two review findings (uevents
reach a privileged container only with `--network host`; `OPTIONS="last_rule"` confines udev) were each disproved by
a 10-second probe, just before they went into the design as fact. In cwchen-twn/dotfiles#220, "the RC bug will
autoremove net-tools from testing" came from a PR's lessons; UDD's key-packages list disproved it (key packages
aren't autoremoved) before it became a rule.
