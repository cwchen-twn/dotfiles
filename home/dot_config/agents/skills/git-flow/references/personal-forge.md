# Personal forge setup: boards, private org, releases

Specifics of the self-hosted Gitea (git.chenantunez.com, `tea`) and its owners. AGENTS.md stays forge-neutral and
points here.

## Gitea boards

One board per owner, and the map (owner → project ID: `catopia` → Homelab, `cwchen-twn` → Workbench) lives in
`devflow` (`BOARDS` in `home/dot_local/bin/executable_devflow`): `devflow start` and `devflow issue` put the issue on
its owner's board. The Gitea API can't list projects, so a new owner's board is one more entry there. GitLab repos have
no board: their issues carry no board entry.

## Branch protection

Gitea repos: the default branch and the `maintenance-branch:` of the repo's Git profile refuse push and force-push and
require the `ci / audit (pull_request)` check; a daily job sets it (renovate-config's CLAUDE.md, "Branch protection",
`make protect`). GitLab repos' default branches refuse force-push, but Maintainers can push directly: the user
accepted that.

Tags are not protected on the server, by decision: the agents and the user push with the same account. On each machine a
pre-push hook of the global git config (`~/.config/git/tag-push-guard.sh`, #476) refuses an agent's push that
publishes, moves or deletes any tag, however it is spelled, unless `AGENT_TAG_PUSH` names it. It stops accidents, not a
bypass: `git push --no-verify` skips it (a settings rule asks on that), and a tag made through a forge's API never
passes it. A push to `main` on a forge or in a window without protection (GitHub, GitLab Maintainers, a new Gitea repo
before the daily job) isn't covered either (#371): auto mode's text names all of these as not routine.

## Releases and private images

Releases are a tag, and CI publishes them: `make release version=X.Y.Z` tags `main`, and the tag's CI builds the
image and the release page. Renovate opens the bump PR in the infra repo, and a human merges and deploys. Images that
carry personal data go to a private org (`catopia`), and so does the repo that builds them: Gitea package visibility
follows the owner, and a package links only to a repo of the same owner. Open code and shared tooling stay on
`cwchen-twn`. Details in git-flow §4 and [delivery.md](delivery.md).
