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

Same flow, three CLIs. `devflow` (home/dot_local/bin) runs on Gitea and GitLab: where a cell names it, run that, and
don't put the raw calls together by hand (they skip its checks, and a raw merge asks). `devflow start` and `devflow
ready` take `--target default|maintenance`, required when the profile has a maintenance-branch. `<n>` is the issue or
PR number, and `<target>` the branch the change merges into (git-flow §0: the default branch, or the maintenance
branch). Bodies are files written first (`issue.md`, `pr.md`), so quoting never breaks.

| Step | Gitea (`tea`) | GitLab (`glab`) | GitHub (`gh`) |
|---|---|---|---|
| Find issue | `tea issues ls --keyword "<words>" --state all` | `glab issue list --search "<words>" --all` | `gh issue list --search "<words>" --state all` |
| Create issue | `devflow issue <owner/repo> --title "<title>" --body-file issue.md` (any repo of this Gitea; checks it, boards it, prints the number) | `devflow issue <group/project> --title "<title>" --body-file issue.md` (in origin's top-level group) | `gh issue create --assignee @me -t "<title>" -F issue.md` |
| Add to board | `devflow start <issue> <slug>` and `devflow issue` add the issue to its owner's board (the map lives in `devflow`) | none: GitLab repos have no board | `gh issue edit <n> --add-project "<title>"` |
| Status comment (post, then edit in place) | `devflow status <issue> [--check N]… <line>` (`devflow start` posts it) | `devflow status <issue> [--check N]… <line>` (`devflow start` posts it) | `gh api "repos/{owner}/{repo}/issues/<n>/comments" -F body=@status.md` (keep `.id`), then `gh api -X PATCH "repos/{owner}/{repo}/issues/comments/<id>" -F body=@status.md` (not `--edit-last`: that edits your latest comment, whichever it is) |
| Draft PR/MR | `devflow ready <issue> --body-file pr.md` [`--target …`] (pushes, opens the `WIP:` draft) | `devflow ready <issue> --body-file pr.md` [`--target …`] (pushes, opens the `Draft:` MR) | `gh pr create --draft --base <target> -t "<type>: <Subject>" -F pr.md` |
| Mark ready | `devflow merge <pr>` drops `WIP:` itself | `devflow merge <pr>` drops `Draft:` itself | `gh pr ready <n>` |
| Update body | `devflow body pr <n> --section "## X" --from FILE` replaces one `##` section under a version guard (`--repo <owner/repo>` for another repo's issue or PR, also on `status` and `lessons`; a whole-body rewrite: `tea pulls edit <n> --description-file pr.md`) | `devflow body pr <n> --section "## X" --from FILE` (a whole-body rewrite: `glab mr update <n> -d "$(cat pr.md)"`) | `gh pr edit <n> -F pr.md` |
| CI status | `devflow ci-wait <pr>` · logs: `tea actions runs logs <id>` | `devflow ci-wait <pr>` · logs: `glab ci trace <job-id>` | `gh pr checks <n> --watch` · `gh run view <id> --log-failed` |
| **Wait for CI** (background) | `devflow ci-wait <pr>`, with `run_in_background` | `devflow ci-wait <pr>`, with `run_in_background` | `gh pr checks <n> --watch --fail-fast` |
| **FF merge** | `devflow merge <pr>` (outside the agent classes, once the user said to merge: `devflow merge-asked <pr>`) | `devflow merge <pr>` (or `devflow merge-asked <pr>`, as on Gitea), once CI passed; only on a project with `merge_method: ff` | `gh pr merge <n> --rebase --delete-branch` |
| **Rebase+FF merge** (the target moved; never a merge-back PR, git-flow §5) | `devflow merge <pr>` sends `Do: rebase` when the target moved (read from the PR, never from an error), never for a merge-back PR | `devflow merge <pr>` rebases once on the server and stops: last line `rebased`, exit 10. The new head needs its own CI: `devflow ci-wait <pr>`, then `devflow merge <pr>` again | ask the user (local rebase + `--force-with-lease`) |
| Clean up | `devflow merge` does it; without a merge `devflow clean <issue>` | the same | `--delete-branch` above |
| Tag pipeline | `tea actions runs ls` | `glab ci list --ref <tag>` | `gh run list --branch <tag>` |
| Open in browser | `tea open pulls <n>` | `glab mr view <n> --web` | `gh pr view <n> --web` |

## Notes

- **Waiting for CI** runs in a Bash call of its own with `run_in_background`, so the harness notifies the session when
  it exits. It never merges: the merge is a separate call afterwards. Its last line is always one word: `success`,
  `failure`, `error`, `no-ci`, `timeout` or `killed`. A SIGKILL can't be trapped, so the reliable signal is the missing
  word: a notification whose output doesn't end in one of them means the wait didn't finish, even with exit code 0
  (git-flow `references/agent-merge.md`, "Watch CI").
- **`tea pulls merge`** defaults to a merge commit whatever the repo's default is: use `devflow merge`.
- **CI on GitLab** is the MR's head pipeline. A cancelled one is `failure`; one that skipped every job (`[ci skip]`,
  or only optional manual jobs) is `no-ci`; one blocked on a required manual job is `error`: someone runs the job,
  then wait again. A pipeline of another commit is never taken for the head's: with none of its own by the third read,
  the head is `no-ci`. When earlier commits of the MR had one, `ci-wait` reads ten times first, and `devflow merge`
  waits for the user (`merge-asked`). Merged results pipelines don't run on the head, so there the wait ends in
  `error` and the user merges.
- **Merging on GitLab.** `devflow merge` takes only projects whose `merge_method` is `ff` and that don't always squash,
  and no MR of a fork, set to squash or straight from the maintenance branch. Whatever else blocks the MR is named as
  GitLab names it (`not_approved`, `discussions_not_resolved`, ...). A conflict shows up as a failed server rebase. On
  another project the user merges.
- **Quick actions.** GitLab runs a line that starts with one (`/merge`, `/close`) in any text sent to it, `glab`'s too:
  `devflow` refuses such a line, even in a fence.
- **GitHub** `--rebase` replays the commits onto the target. With a branch already rebased, the result is the
  fast-forward equivalent.
- **Gitea boards.** The owner → board map lives in `devflow` (`BOARDS`). The 1.27 API can't list projects or move a card
  between columns: closing the issue marks the card done, and moving columns is manual in the UI.
- **Push mirrors.** If a repo's GitHub copy is a push mirror of Gitea, all issue, PR and merge work happens on Gitea;
  the mirror follows by itself.
- **Closing keywords** (`Closes #N`, `Fixes #N`) work on all three forges when they appear in the PR body or in a
  commit that reaches the default branch.
