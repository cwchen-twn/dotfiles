# Load a changed web page once before handing back

Moved from the `implementer` agent definition.

Run it in one Bash call (shell state doesn't carry over). `curl -s <url>` must fail first: a server already there is
another worktree's or the user's, so report blocked. Start the repo's server (`make run`, or the target its Makefile
names) in its own process group (`set -m`):
`mkdir -p build; set -m; make run >build/server.log 2>&1 & pid=$!; set +m; trap 'kill -- -"$pid"' EXIT`, wait with
`curl -fsS -o /dev/null --retry-connrefused --retry 30 --retry-delay 1 <url>` (the one wait allowed here), check
`kill -0 "$pid"`, then load it headless (Chromium or Chrome if Brave is missing):
`brave-browser --headless --enable-logging=stderr --v=0 --virtual-time-budget=5000 --dump-dom <url> 2>&1`.
A `CONSOLE` line, or a DOM missing what the load should render, is a defect; the exit status is 0 either way.
Example: hispydevelopteam/PoliciaAPI!310, where a select never loaded and the gate passed.
