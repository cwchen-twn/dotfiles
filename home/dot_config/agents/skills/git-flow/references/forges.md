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

Same flow, three CLIs. `<n>` is the issue or PR number, and `<target>` the branch the change merges into (git-flow
§0: the default branch, or the maintenance branch). Bodies are files written first (`issue.md`, `pr.md`), so quoting
never breaks.

| Step | Gitea (`tea`) | GitLab (`glab`) | GitHub (`gh`) |
|---|---|---|---|
| Find issue | `tea issues ls --keyword "<words>" --state all` | `glab issue list --search "<words>" --all` | `gh issue list --search "<words>" --state all` |
| Create issue | `tea issues create -t "<title>" --description-file issue.md -a <me>` | `glab issue create --assignee @me -t "<title>" -d "$(cat issue.md)"` | `gh issue create --assignee @me -t "<title>" -F issue.md` |
| Add to board | `tea api -X PATCH "repos/{owner}/{repo}/issues/<n>" -d '{"projects":[<id>]}'` | none: GitLab repos have no board | `gh issue edit <n> --add-project "<title>"` |
| Status comment (post, then edit in place) | `jq -n --rawfile b status.md '{body:$b}' \| tea api -X POST "repos/{owner}/{repo}/issues/<n>/comments" -d @-` (keep `.id`), then the same into `-X PATCH "repos/{owner}/{repo}/issues/comments/<id>"` | `glab api -X POST "projects/:id/issues/<n>/notes" -f body="$(cat status.md)"` (keep `.id`), then `-X PUT "projects/:id/issues/<n>/notes/<id>"` | `gh api "repos/{owner}/{repo}/issues/<n>/comments" -F body=@status.md` (keep `.id`), then `gh api -X PATCH "repos/{owner}/{repo}/issues/comments/<id>" -F body=@status.md` (not `--edit-last`: that edits your latest comment, whichever it is) |
| Draft PR/MR | `tea pulls create --draft --head <branch> -b <target> -t "<type>: <Subject>" --description-file pr.md` | `glab mr create --draft --source-branch <branch> --target-branch <target> --assignee @me --remove-source-branch -t "<type>: <Subject>" -d "$(cat pr.md)"` | `gh pr create --draft --base <target> -t "<type>: <Subject>" -F pr.md` |
| Mark ready | `tea pulls edit <n> -t "<title without WIP:>"` | `glab mr update <n> --ready` | `gh pr ready <n>` |
| Update body | `tea pulls edit <n> --description-file pr.md` | `glab mr update <n> -d "$(cat pr.md)"` | `gh pr edit <n> -F pr.md` |
| CI status | `tea actions runs ls` · `tea actions runs logs <id>` | `glab ci list` · `glab ci trace <job-id>` | `gh pr checks <n> --watch` · `gh run view <id> --log-failed` |
| **Wait for CI** (background) | the loop in Notes, "Waiting for CI" | a bounded loop on `glab mr view <n> -F json` (Notes, "Waiting for CI") | `gh pr checks <n> --watch --fail-fast` |
| **FF merge** | `tea api -X POST "repos/{owner}/{repo}/pulls/<n>/merge" -d '{"Do":"fast-forward-only","delete_branch_after_merge":true}'` | `glab mr update <n> --ready` (a draft can't merge), then `glab mr merge <n> --yes` (project `merge_method: ff`; auto-merge is on by default: it merges when the pipeline passes) | `gh pr merge <n> --rebase --delete-branch` |
| **Rebase+FF merge** (the target moved; never a merge-back PR, git-flow §5) | `tea api -X POST "repos/{owner}/{repo}/pulls/<n>/merge" -d '{"Do":"rebase","delete_branch_after_merge":true}'` | `glab mr merge <n> --rebase --yes` (server-side rebase, no force-push) | ask the user (local rebase + `--force-with-lease`) |
| Clean up | `tea pulls clean <n>` | `--remove-source-branch` above | `--delete-branch` above |
| Tag pipeline | `tea actions runs ls` | `glab ci list --ref <tag>` | `gh run list --branch <tag>` |
| Open in browser | `tea open pulls <n>` | `glab mr view <n> --web` | `gh pr view <n> --web` |

## Notes

- **Gitea drafts** are PRs whose title starts with `WIP:`. `--draft` adds the prefix, and marking the PR ready means
  editing the title to remove it. The API reads a draft as `mergeable: false`: mark it ready before the merge call.
- **Waiting for CI** runs in a Bash call of its own with `run_in_background`, so the harness notifies the session when
  it exits. It never merges: the merge is a separate call afterwards. Its last line is always one word: `success`,
  `failure`, `error`, `no-ci`, `timeout` or `killed` (and `rebase` on GitLab). On Gitea, poll the head commit's
  combined status (empty or `pending` until the runs report; ~30 min cap):

  ```bash
  sha=$(tea api "repos/{owner}/{repo}/pulls/<n>" | jq -r .head.sha) # the PR's head, not the local checkout
  trap 'echo killed; exit 143' TERM INT HUP
  for i in $(seq 90); do
      s=$(tea api "repos/{owner}/{repo}/commits/$sha/status" | jq -r '.state // empty')
      case $s in success | failure | error) echo "$s" && exit 0 ;; esac
      # Gitea creates the runs when the push lands: none after ~40 s means the workflows' paths filters skipped it
      if [ "$i" = 3 ] && [ "$(tea api "repos/{owner}/{repo}/actions/runs?head_sha=$sha" | jq .total_count)" = 0 ]; then
          echo no-ci && exit 0
      fi
      sleep 20
  done
  echo timeout
  ```

  A SIGKILL can't be trapped, so the reliable signal is the missing word: a notification whose output doesn't end in
  one of them means the wait didn't finish, even with exit code 0 (git-flow `references/agent-merge.md`, "Watch CI").

- **Gitea merge style.** `tea pulls merge` supports only `merge|rebase|squash|rebase-merge`, and **defaults to `merge`
  (a merge commit) whatever the repo's default is**. Use the API call above for fast-forward-only.
  - If the API answers 405 or 409, the target has moved. Don't rebase locally or force-push: merge with the
    **Rebase+FF** row, which rebases on the server and fast-forwards (linear history; Gitea rewrites the
    committer). It needs the repo's "Rebase then fast-forward" merge style enabled (Settings → Pull requests). A
    conflict there stops the merge: report it. Never on a merge-back PR (git-flow §5): the rebase drops its merge
    commit.
- **Waiting for CI on GitLab.** `glab mr merge <n> --yes` has auto-merge on by default (it merges when the pipeline
  succeeds), so the background wait only has to notice the merge or a failure. Same rules as the Gitea loop (a Bash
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
  server, as Gitea's `"Do":"rebase"` does: never a local rebase and force-push. `glab issue create` prints
  `.../-/work_items/<n>` URLs, not `/-/issues/<n>`: take the number from the last path segment. GitLab repos have no
  board (personal-forge.md).
- **GitHub** `--rebase` replays the commits onto the target. With a branch already rebased, the result is the
  fast-forward equivalent.
- **Gitea boards.** `tea issues create` takes no project, hence the separate call. `projects` *replaces* the issue's
  list, so read `.projects` first if it may already be on one. The 1.27 API can't list projects
  (IDs are in personal-forge.md)
  or move a card between columns: closing the issue marks the card done, and moving columns is manual in the UI.
- **Push mirrors.** If a repo's GitHub copy is a push mirror of Gitea, all issue, PR and merge work happens on Gitea;
  the mirror follows by itself.
- **Closing keywords** (`Closes #N`, `Fixes #N`) work on all three forges when they appear in the PR body or in a
  commit that reaches the default branch.
