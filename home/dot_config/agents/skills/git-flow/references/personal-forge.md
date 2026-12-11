# Personal forge setup: boards, private org, releases

Specifics of the self-hosted Gitea (git.chenantunez.com, `tea`) and its owners. AGENTS.md stays forge-neutral and
points here.

## Gitea boards

One board per owner (owner → project ID): `catopia` → Homelab (1), `cwchen-twn` → Workbench (2). Every new issue goes
on its owner's board (git-flow §1; the call is in forges.md, "Add to board"). The Gitea API can't list projects, so
the IDs live here; a new owner's board is one more entry. GitLab repos have no board: their issues carry no board
entry.

## Releases and private images

Releases are a tag, and CI publishes them: `make release version=X.Y.Z` tags `main`, and the tag's CI builds the
image and the release page. Renovate opens the bump PR in the infra repo, and a human merges and deploys. Images that
carry personal data go to a private org (`catopia`), and so does the repo that builds them: Gitea package visibility
follows the owner, and a package links only to a repo of the same owner. Open code and shared tooling stay on
`cwchen-twn`. Details in git-flow §4 and [delivery.md](delivery.md).
