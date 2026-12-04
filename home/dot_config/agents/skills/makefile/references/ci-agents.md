# Agents in CI on untrusted input

How to run Claude (`claude -p`) unattended in a CI workflow on input nobody vetted: job postings, issues, scraped
pages, anything an outsider can write. The input can carry instructions, so the step is built so that following
them can't reach anything that matters. Learned in cwchen-twn/career#10 (the weekly apply loop).

## 1. Check the permission rules headlessly before relying on them

Permission rules that look right can match nothing. Before the workflow relies on them, run one tiny
`claude -p --permission-mode dontAsk` locally with the same `--allowedTools` and `--disallowedTools`. Ask it to try
one allowed path and one denied path, and read the CLI's warnings. Seen in career#10:

- `Write(path)` is "not matched by file permission checks". `Edit(path)` rules cover all the file-editing tools.
- A `Read(~/**)` deny locked the agent out of its own checkout, which lives under `~`.
- Allow by path (`Read(./**)`, `Edit(<output dir>/**)`) and let `dontAsk` refuse the rest. Don't rely on a deny-list.

## 2. What an LLM step on untrusted input gets

- **No network.** Plain code (a make target, no model) fetches the input beforehand. The agent's tools leave out
  `WebFetch`, `WebSearch` and any Bash that reaches the network.
- **Only its own secret.** Remove the runner's tokens from its environment:
  `env -u GITHUB_TOKEN -u GITEA_TOKEN -u ACTIONS_RUNTIME_TOKEN … claude -p …`. Pass `--strict-mcp-config` and
  `--setting-sources project`, so no user MCP server or setting comes along.
- **Write access only to its output directory**: `Edit(<output dir>/**)`, nothing else.
- **A plain-git guard** between it and any later step that runs repo code with a token. Before that step, this must
  print nothing; otherwise the job fails:

  ```sh
  git status --porcelain --untracked-files=all -- . ':(exclude)<output dir>'
  ```

  The guard is git, not the model: a changed `Makefile` or script would otherwise run with the token.

Cap the run as well: `--max-turns`, `--max-budget-usd`, `--no-session-persistence`.

## Worked example

cwchen-twn/career: the `week/evaluate` target in `Makefile`, and `.gitea/workflows/weekly.yaml`, which runs
`make week`, then `make week/evaluate`, then the guard, then `make week/publish` with the token. They are on the
`9-apply-loop` branch until career#10 merges.
