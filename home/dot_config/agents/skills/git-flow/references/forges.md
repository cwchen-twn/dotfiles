# Forge commands

## Detect the forge

```bash
git remote get-url origin
```

| Remote host | Forge | CLI |
|---|---|---|
| your Gitea host (e.g. `git.<domain>`) | Gitea | `tea` |
| `gitlab.com` or a GitLab host | GitLab | `glab` |
| `github.com` | GitHub | `gh` |

When in doubt, `glab repo view` / `tea repos ls` / `gh repo view` tells which login works. A GitHub repo that is only a
**push mirror** of Gitea is never worked on directly: use the Gitea origin.

## Commands

Same flow, three CLIs. `devflow` (home/dot_local/bin) runs on Gitea and, for creating issues, the status comment, the
draft PR/MR and body updates, on GitLab: where a cell names it, run that. `devflow start` and `devflow ready` take
`--target default|maintenance`, required when the profile has a maintenance-branch. `<n>` is the issue or PR number, and
`<target>` the branch the change merges into (git-flow §0: the default branch, or the maintenance branch). Bodies are
files written first (`issue.md`, `pr.md`), so quoting never breaks.

| Step | Gitea (`tea`) | GitLab (`glab`) | GitHub (`gh`) |
|---|---|---|---|
| Find issue | `tea issues ls --keyword "<words>" --state all` | `glab issue list --search "<words>" --all` | `gh issue list --search "<words>" --state all` |
| Create issue | `devflow issue <owner/repo> --title "<title>" --body-file issue.md` (any repo of this Gitea; checks it, boards it, prints the number) | `devflow issue <group/project> --title "<title>" --body-file issue.md` (in origin's top-level group) | `gh issue create --assignee @me -t "<title>" -F issue.md` |
| Add to board | `devflow start <issue> <slug>` and `devflow issue` add the issue to its owner's board (the map lives in `devflow`) | none: GitLab repos have no board | `gh issue edit <n> --add-project "<title>"` |
| Status comment (post, then edit in place) | `devflow status <issue> [--check N]… <line>` (`devflow start` posts it) | `devflow status <issue> [--check N]… <line>` (`devflow start` posts it) | `gh api "repos/{owner}/{repo}/issues/<n>/comments" -F body=@status.md` (keep `.id`), then `gh api -X PATCH "repos/{owner}/{repo}/issues/comments/<id>" -F body=@status.md` (not `--edit-last`: that edits your latest comment, whichever it is) |
| Draft PR/MR | `devflow ready <issue> --body-file pr.md` [`--target …`] (pushes, opens the `WIP:` draft) | `devflow ready <issue> --body-file pr.md` [`--target …`] (pushes, opens the `Draft:` MR) | `gh pr create --draft --base <target> -t "<type>: <Subject>" -F pr.md` |
| Mark ready | `devflow merge <pr>` drops `WIP:` itself | `glab mr update <n> --ready` | `gh pr ready <n>` |
| Update body | `devflow body pr <n> --section "## X" --from FILE` replaces one `##` section under a version guard (`--repo <owner/repo>` for another repo's issue or PR, also on `status` and `lessons`; a whole-body rewrite: `tea pulls edit <n> --description-file pr.md`) | `devflow body pr <n> --section "## X" --from FILE` (a whole-body rewrite: `glab mr update <n> -d "$(cat pr.md)"`) | `gh pr edit <n> -F pr.md` |
| CI status | `devflow ci-wait <pr>` · logs: `tea actions runs logs <id>` | `glab ci list` · `glab ci trace <job-id>` | `gh pr checks <n> --watch` · `gh run view <id> --log-failed` |
| **Wait for CI** (background) | `devflow ci-wait <pr>`, with `run_in_background` | a bounded loop on `glab mr view <n> -F json` (Notes, "Waiting for CI") | `gh pr checks <n> --watch --fail-fast` |
| **FF merge** | `devflow merge <pr>` (outside the agent classes, once the user said to merge: `devflow merge-asked <pr>`) | `glab mr update <n> --ready` (a draft can't merge), then `glab mr merge <n> --yes` (project `merge_method: ff`; auto-merge is on by default: it merges when the pipeline passes) | `gh pr merge <n> --rebase --delete-branch` |
| **Rebase+FF merge** (the target moved; never a merge-back PR, git-flow §5) | `devflow merge <pr>` sends `Do: rebase` when the target moved (read from the PR, never from an error), never for a merge-back PR | `glab mr merge <n> --rebase --yes` (server-side rebase, no force-push) | ask the user (local rebase + `--force-with-lease`) |
| Clean up | `tea pulls clean <n>` | `--remove-source-branch` above | `--delete-branch` above |
| Tag pipeline | `tea actions runs ls` | `glab ci list --ref <tag>` | `gh run list --branch <tag>` |
| Open in browser | `tea open pulls <n>` | `glab mr view <n> --web` | `gh pr view <n> --web` |

## Notes

- **Waiting for CI** runs in a Bash call of its own with `run_in_background`, so the harness notifies the session when
  it exits. It never merges: the merge is a separate call afterwards. Its last line is always one word: `success`,
  `failure`, `error`, `no-ci`, `timeout` or `killed` (and `rebase` on GitLab). On Gitea that is `devflow ci-wait <pr>`;
  the loop below is GitLab's. A SIGKILL can't be trapped, so the reliable signal is the missing word: a notification
  whose output doesn't end in one of them means the wait didn't finish, even with exit code 0 (git-flow
  `references/agent-merge.md`, "Watch CI").
- **`tea pulls merge`** defaults to a merge commit whatever the repo's default is: use `devflow merge`.
- **Waiting for CI on GitLab.** `glab mr merge <n> --yes` has auto-merge on by default (it merges when the pipeline
  succeeds), so the background wait only has to notice the merge or a failure. Same rules as `devflow ci-wait` (a Bash
  call of its own with `run_in_background`, last line one of the usual words); `.state` is `merged`, `closed` or
  `opened`, and `.head_pipeline.status` is `failed` on a failed pipeline (~30 min cap). A failed `glab` call prints
  `error`, never `no-ci`. On an ff-only project, an MR whose target moved can't merge: `.detailed_merge_status` turns
  `need_rebase`, and the loop prints `rebase`, which sends the agent to the Rebase+FF row:

  ```bash
  trap 'echo killed; exit 143' TERM INT HUP
  for i in $(seq 90); do
      j=$(glab mr view <n> -F json) && s=$(echo "$j" | jq -er .state) || { echo error && exit 0; }
      p=$(echo "$j" | jq -r '.head_pipeline.status // empty')
      [ "$(echo "$j" | jq -r '.detailed_merge_status // empty')" = need_rebase ] && echo rebase && exit 0
      case $s in
          merged) if [ -n "$p" ]; then echo success; else echo no-ci; fi && exit 0 ;; # no pipeline: merged at once
          closed) echo error && exit 0 ;;
      esac
      case $p in failed | canceled) echo failure && exit 0 ;; esac
      if [ "$i" = 3 ] && [ "$(echo "$j" | jq -r '.head_pipeline // empty')" = "" ]; then echo no-ci && exit 0; fi
      sleep 20
  done
  echo timeout
  ```

- **GitLab** fast-forwards only when the project's `merge_method` is `ff`. A draft MR can't merge: run
  `glab mr update <n> --ready` first. When the target moved, `glab mr merge <n> --rebase --yes` rebases on the
  server, as Gitea's `"Do":"rebase"` does: never a local rebase and force-push. GitLab repos have no board
  (personal-forge.md). GitLab runs a line that starts with a quick action (`/merge`, `/close`) in any
  text sent to it, `glab`'s too: `devflow` refuses such a line, even in a fence.
- **GitHub** `--rebase` replays the commits onto the target. With a branch already rebased, the result is the
  fast-forward equivalent.
- **Gitea boards.** The owner → board map lives in `devflow` (`BOARDS`). The 1.27 API can't list projects or move a card
  between columns: closing the issue marks the card done, and moving columns is manual in the UI.
- **Push mirrors.** If a repo's GitHub copy is a push mirror of Gitea, all issue, PR and merge work happens on Gitea;
  the mirror follows by itself.
- **Closing keywords** (`Closes #N`, `Fixes #N`) work on all three forges when they appear in the PR body or in a
  commit that reaches the default branch.
