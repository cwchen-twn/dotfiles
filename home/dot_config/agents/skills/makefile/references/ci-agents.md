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
- **A plain-git guard** between it and any later step that runs repo code with a token. The guard is git, not the
  model: a changed `Makefile` or script would otherwise run with the token. It fails the job unless both hold:
  - nothing outside the output directory changed:

    ```sh
    git status --porcelain --untracked-files=all -- . ':(exclude)<output dir>'
    ```

  - inside it, every new or changed path is on an allowlist of exact paths (`<output dir>/<item>/eval.md`, …), with
    gitignored files listed too (`--ignored`). "Only this folder changed" is not enough: a planted config, or a
    `node_modules/` or `.env` hidden by `.gitignore`, sits inside the folder. A quoted path (odd characters) or a
    rename never matches the allowlist, so it is refused:

    ```sh
    git status --porcelain --untracked-files=all --ignored -- <output dir> | sed -E 's/^.{3}//' \
      | grep -Ev '^<output dir>/([^/]+/eval\.md|tracker\.md)$'
    ```

    Any output fails the job.

Cap the run as well: `--max-turns`, `--max-budget-usd`, `--no-session-persistence`.

## 3. Tools that run after the agent

Any lint, format or build tool that runs after the agent has written files runs on what the agent wrote, outside its
sandbox. It gets:

- **Its files by name**: literal paths from a NUL-safe list (`git ls-files -z … | xargs -0`), never a glob or a
  directory walk that picks up whatever the agent added.
- **Its config by name**, with per-directory discovery checked and turned off where the tool allows it. Many tools
  read a config next to the files they lint, and some configs are code: markdownlint-cli2's
  `.markdownlint-cli2.cjs`/`.mjs`, ESLint's `eslint.config.*`, Prettier's `.prettierrc.*`/`prettier.config.*`,
  ruff's `pyproject.toml`/`ruff.toml`. One planted in the output directory runs, or rewrites the rules, before the
  publish step with the token. The allowlist guard (§2) refuses such a file; naming the config is the second wall.

Seen in cwchen-twn/career#35: a `make week/lint` that ran `markdownlint-cli2` over the repo after the agent, behind
a guard that checked only "nothing outside `applications/` changed".

## Worked example

cwchen-twn/career: the `week/evaluate` and `week/lint` targets in `Makefile`, and `.gitea/workflows/weekly.yaml`,
which runs `make week`, then `make week/evaluate`, then the guard (the step "Check that only the evaluations
changed", with the exact-path allowlist since career#35), then `make week/lint` (named files, named config,
`--no-globs`), then `make week/publish` with the token.
