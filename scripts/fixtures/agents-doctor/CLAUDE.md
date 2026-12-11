# CLAUDE.md

**$REPO_NAME**: $REPO_DESCRIPTION

**Status:** new project. Run `/kickoff` to explain the idea and start the product docs.

## Where things are

- `docs/product/`: the PRD, user flows, sitemap and HTML mockups (`product-docs` skill). They are the source of truth
  for what gets built.
- `openspec/`: change proposals and specs, created from the product docs with `/openspec-propose`. A proposal's
  `tasks.md` ends with a `Merge:` line (`openspec/config.yaml` rules). The proposal session stops at the written
  proposal for the user's review and never starts `/openspec-apply-change`. Approving the proposal is approving the
  plan: then run the `handoff` skill, which files the implementation issue from the proposal (`Merge:` line
  included) and launches that session.

## Commands

Tool versions are pinned in `mise.toml`; the Makefile puts them first on PATH. Run `make help` for the full list.

- `make init`: install the pinned tools and the git hooks (once per clone): `make lint` on commit, `make audit` on push.
- `make tidy`: format.
- `make lint`: static checks, quick enough for every commit.
- `make test`: tests.
- `make audit`: the gate, `lint` + `test` + gitleaks, before every push and in CI. Never bypassed.

No stack is chosen yet. When it is, add its snippet to the Makefile and its runtime to `mise.toml` (`makefile` skill).

Renovate keeps the pins current (`renovate.json`, preset `local>cwchen-twn/renovate-config:fast`: weekly). Patch bumps
of mise and CI version pins merge themselves on green CI; CI actions and pre-commit hooks are pinned to commit hashes
and always wait for review. When the stack is chosen, add its manager (`gomod`, `bun`, ...) to `enabledManagers`. For a
slow-moving repo, switch the preset to `:stable` (one grouped PR a month).

## CI runners

Workflows ask for what a job needs (catopia/hcloud#212; the table is in hcloud's `k3s/helm/act-runner/CLAUDE.md` →
*Labels*):

- `runs-on: linux`, the pool, by default. Checkout and the API use the public name; the in-cluster URL does not exist
  there.
- `runs-on: registry-push` only for a job that pushes an image: only the hcloud VPS gets a layer past Cloudflare's
  100 MB cap. It keeps the in-cluster `github-server-url` for checkout.
- `runs-on: hcloud` only for a job about that box. Never `ubuntu-latest`: it is being retired.
- `runs-on: privileged` only for a job that needs a privileged container (loop devices, udisks, mounts): on every
  other label job containers are unprivileged and run no udev or systemd. It is `histesting-gitea-runner-privileged`
  (hispydevelopteam/PoliciaAPI#174, not in hcloud's table): job containers already privileged (no `--privileged` in
  `container.options`), one job at a time, effectively root on the node. Its default image is `node:22-bookworm`, whose
  libblockdev 2 and udisks 2.9 are too old for current udisks: a udisks job sets
  `container: image: node:22-trixie@sha256:…` (node, for the JavaScript actions). Give the job `needs:` on the gate and
  a `timeout-minutes:`, and treat an `if:` that skips fork PRs as a first filter only: the boundary is Gitea's approval
  of fork PRs. cwchen-twn/catopia-disk's `e2e` job in `.gitea/workflows/ci.yaml` is the worked example.
- If the repo adds actionlint, list `registry-push`, `hcloud` and `privileged` in `.gitea/actionlint.yaml`
  (`self-hosted-runner.labels`, passed with `-config-file`).

## Releasing

Off until the project ships something. To turn it on (git-flow §4, makefile skill):

1. Git profile: `tags: vX.Y.Z`, plus `release:` and/or `image:`.
2. Copy the makefile skill's `templates/release.sh` to `scripts/` and paste `templates/release.mk` into the Makefile.
3. Rename `.gitea/workflows/image.yaml.example` (runs on `registry-push`) and/or `release.yaml.example` (`linux`)
   to `.yaml`. Their secrets (`REGISTRY_USER`, `REGISTRY_TOKEN`, `RELEASE_TOKEN`, `GH_PUBLIC_TOKEN`) are user-level
   on cwchen-twn and org-level on catopia, so a repo needs none of its own; a repo secret of the same name would
   override them. Images with personal data go to a private org: package visibility follows the owner.
4. `make release version=X.Y.Z summary="..."` previews; `confirm=yes` tags and pushes, and CI publishes.

## Git profile

```text
issue-first: yes
branch: <issue>-<slug>
merge: fast-forward-only
commit-style: reasoned-list
tags: none                       # vX.Y.Z once it ships releases (make release)
release: none                    # page | goreleaser: what CI makes of a vX.Y.Z tag
image: none                      # or git.chenantunez.com/<owner>/<name>
gate: make audit                 # pre-push hook and Gitea Actions (.gitea/workflows/ci.yaml); make lint on commit
```

Gitea (`$REPO_OWNER/$REPO_NAME`, `tea`) is the source.
