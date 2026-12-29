# devflow fixtures

Fixtures for the `scripts/check-devflow*.sh` suites (not the GitLab ones, below), which run
`home/dot_local/bin/executable_devflow` against `fake-tea` (a fake `tea api` that answers from these files, logs each
request and fails with exit 99 on one it has no route for).

## Real captures

Captured on 2026-12-15 from the self-hosted Gitea 1.27.0 with tea 0.16.0 (`tea api`, with `-i` where a header file
exists), then trimmed. Field names and values are the server's. Trimming: the user objects keep only `id`, `login`,
`login_name`, `full_name`, `html_url` and `username` (the email, avatar, location, website and login times are
dropped, because this repo is public); a body is cut to the part devflow reads; repository objects are dropped from the
PR and the runs.

| File | Capture |
|---|---|
| `issue-388.json` | GET issue 388, with `projects` and `content_version`; the body is cut to its criteria |
| `comments-390.json` | GET comments of issue 390, a status comment written by hand (no devflow marker) |
| `comments-empty.json` | GET comments of an issue with none |
| `patch-issue-201.json` | PATCH an issue: **201 Created** (a comment PATCH answers 200), the body cut like `issue-388.json` |
| `issue-408.json`, `patch-issue-408-201.json` | `devflow body issue 408 --section "## Details"` on the real issue: its GET (`content_version` 0) and its PATCH (**201**, `content_version` 1); the body is cut to `## Details` and what follows |
| `pull-412.json`, `patch-pull-412-201.json` | `devflow body pr 412 --section "## Testing done"` on the real PR: its GET (`content_version` 0) and its PATCH (**201**, `content_version` 1); the body is cut to `## Testing done` and what follows |
| `comment-1508-pr.json` | GET a comment of PR 22: `issue_url` empty, `pull_request_url` set (the mirror image of an issue's comment) |
| `post-comment-201.json` | POST a comment: 201 |
| `err-404.json` | the 404 body (`tea api` exits 0 on it); GET of a missing repo or owner answers the same body (checked 2026-12-21), so the repo lookups reuse it |
| `err-409-content-version.json` | the 409 of a stale `content_version` (the swagger says 412) |
| `hdr-409.txt`, `hdr-201.txt` | the `tea api -i` stderr of those two responses, headers cut to the ones without tokens |
| `post-issue-201.json` | `devflow issue`: POST an issue: **201 Created** (captured 2026-12-21 on a throwaway issue, closed after): `projects` null, `content_version` 0, `repository.full_name` names the repo |
| `repo-catopia-deskhud.json` | GET `repos/cwchen-twn/catopia-deskhud`: 200, trimmed (`full_name`, `html_url`, `has_issues`, `archived`, `owner`, ...) |
| `pull-files-395.json` | GET `pulls/395/files`: 200, 22 entries `{filename, status, additions, deletions, changes, html_url, contents_url, raw_url}` (`X-Total-Count: 22`, the PR's `changed_files` 22) |
| `runs-empty.json` | `actions/runs?head_sha=` of a commit without runs: `total_count` 0 and an empty `workflow_runs` |
| `status-nostatus-404.json` | `commits/<sha>/status` of a commit the server doesn't have: 404 `object does not exist` |
| `pull-renovate-27.json` | renovate-config #27 (merged), a real Renovate PR: no labels, the update type only in the body's table (release notes trimmed). Its tests route it under this repo's path |
| `pull-renovate-26.json` | renovate-config #26 (merged), the mise `tools` manager: header `Package \| Type \| Update \| Change`, patch (trimmed like #27) |
| `pull-395.json` | GET a merged PR: `head.ref` is `refs/pull/395/head`, the branch only in `head.label` |
| `status-395.json` | the combined commit status with both `(pull_request)` and `(push)` contexts |
| `runs-395.json` | `actions/runs?head_sha=` |
| `post-pull-201.json`, `post-pull-201-nonumber.json` | `POST pulls` (201): PR 407, `draft` true, `mergeable` false, `head.label` `402-flow`; the second has `number` removed |
| `pull-407-open.json` | `GET pulls/407` (200) of the open WIP PR, trimmed body |
| `status-407-pending.json` | the combined status while CI runs: `pending`, `sha` set, one `ci / audit (pull_request)` `pending` |
| `runs-407-pending.json` | `actions/runs?head_sha=` while CI runs: one `pull_request` run `in_progress`, without a `conclusion` key |
| `pull-335.json` | GET a closed, unmerged PR (dotfiles #335, captured 2026-12-21): `state` closed, `merged` false, `merge_commit_sha` null, `head.label` `325-guard-worktree-to-be`; trimmed, the body cut to its `Closes #325` line |
| `pulls-list.json` | `GET pulls?state=all&limit=50&page=1`: 200, newest first. The real page holds 50 entries (the repo had 171 PRs); kept are #433 and #432 (merged) and #335 (closed unmerged), trimmed like `pull-335.json`, so the short list reads as the last page. Gitea ignores a `head=` filter on this list (checked: the answer was the same newest PRs), so `devflow clean` reads pages |
| `pulls-empty.json` | the same query one page past the end: 200 and `[]` |

`pull-395.json` is the PR as read after a merge and `status-395.json` the CI that passed on the head commit (the head
sha equals the merge commit: a fast-forward); `runs-395.json` is the run list with two runs.

## Stand-ins

Not captured from the server; each is derived by hand from a real capture above and must be replaced by a real one
before the PR is ready (the brief lists what is still to capture):

| File | Derived from | How |
|---|---|---|
| `issue-388-noboard.json` | `issue-388.json` | `projects` emptied |
| `issue-388-closed.json` | `issue-388.json` | `state` set to `closed` |
| `comments-flow.json` | `comments-390.json` | the body replaced by one in the shape devflow writes (marker first line, three criteria, a log) |
| `comments-flow-other-user.json` | `comments-flow.json` | another author |
| `patch-comment-200.json` | `post-comment-201.json` | the PATCH answer of a comment (status 200 is real) is assumed to be the comment |
| `patch-issue-201-noboard.json` | `patch-issue-201.json` | `projects` emptied |
| `issue-388-merge-agent.json` | `issue-388.json` | `Merge: agent (a reason)` appended to the body |
| `pull-390-merged.json` | `pull-395.json` | `number` set to 390, the number the merge cases use |
| `pull-open-planned.json`, `pull-open-planned-ready.json`, `pull-open-planned-notmergeable.json`, `pull-open-planned-moved.json` | `pull-395.json` | an open PR: `state` open, not merged, `head.label` `390-harness-log`, a body with the line `Merge: agent (agreed in plan)`; the WIP variant has `WIP:` in the title and `mergeable` false (as Gitea reads a draft), the ready one `mergeable` true; `moved` has another head sha. `pull-407-open.json` is the real open WIP PR, but it holds 103 files, issue 402 and a trimmed body, so these keep the merge cases' numbers |
| `pull-open-plain.json`, `pull-open-plain-ready.json` | `pull-395.json` | the same without the `Merge:` line |
| `pull-open-mergeback.json`, `pull-open-badlabel.json` | `pull-395.json` | `head.label` `release` (a merge-back PR) and `390-x;id` |
| `pull-files-docs.json`, `-agents`, `-code`, `-claudemd`, `-agentsmd`, `-rtkmd`, `-rename`, `-docs-png`, `-page1`, `-page2` | `pull-files-395.json` | lists of the same entry shape with other names (`previous_filename` on the rename is assumed from the API's name for it); page1 holds 50 entries and page2 three |
| `pull-open-plain-22.json`, `-1`, `-5`, `-53`, `-53-ready` | `pull-open-plain.json` | only `changed_files` changed (22 matches the real file list; 53 is page1 + page2; 5 never matches) |
| `pull-renovate-27-open.json` and `-major`, `-digest`, `-mixed`, `-notable` | `pull-renovate-27.json` | open, not merged; the table's Update cell changed, a second row added, or no table; `changed_files` 2 |
| `status-renovate-27.json` | `status-395.json` | `sha` set to the Renovate PR's head |
| `issue-390-merge-agent.json`, `issue-390-merge-ask.json` | `issue-388.json` | `number` 390 and a `Merge: agent` or `Merge: ask` line |
| `pull-mergeback-merged.json`, `pull-closed-unmerged.json`, `comments-flow-merged.json` | `pull-390-merged.json`, `pull-open-plain.json`, `comments-flow.json` | label `release`; closed and not merged; a log line `merged as` already in the comment |
| `status-nostatuses.json`, `status-failure.json,`status-warning.json`,`status-weird.json` | `status-395.json` | no statuses with `sha` empty (a pushed commit without statuses is not captured, an empty sha is assumed), `failure` and `warning` on the `(pull_request)` context, and a `statuses` list holding a number |
| `runs-malformed.json` | `runs-395.json` | an answer without `total_count` |
| `merge-200.txt` | none | the empty 200 answer of the merge call (assumed) |
| `err-405-merge.json` | `err-404.json` | the 404 body shape with a message of our own, for a failed merge call (a failed rebase, a 405 that is not a moved target; not captured); a 409 reuses `err-409-content-version.json` |
| `err-500-merge.json` | `err-404.json` | the 404 body shape with the message of the 500 that Gitea 1.27.0 answered to a fast-forward-only merge of a diverged branch, as printed by devflow (cwchen-twn/dotfiles#411; unwrapped from the terminal's line wrapping, the hint is git's standard text). **Built from the printed message, not captured**: the raw body was never saved |
| `pull-open-*.json`, `pull-renovate-27-open.json`, `pull-renovate-27-fixes-open.json` | `pull-395.json`, `pull-renovate-27.json` | unless a row below says otherwise, `merge_base` set equal to `base.sha`, so a merge case reads as not diverged (the derived merged PRs have another `merge_base`, which would read as diverged) |
| `pull-open-planned-diverged.json`, `pull-open-planned-moved-diverged.json`, `pull-open-mergeback-diverged.json` | the `-ready`, `-moved` and `-mergeback` files before that change | `merge_base` differs from `base.sha`, which is a made-up sha that is not the head's: the target moved |
| `pull-open-mergeback-issue-diverged.json`, `pull-open-mergeback-issue-2-diverged.json` | `pull-open-mergeback-diverged.json` | `head.label` `390-merge-back` and `390-merge-back-2`, the names git-flow's multi-branch.md gives a merge-back branch |
| `pull-open-planned-landed.json` | `pull-open-planned-ready.json` | still open, `base.sha` is the PR's own head and `merge_base` the old one: a fast-forward that landed before the PR is marked merged (assumed, not captured) |
| `pull-open-planned-nomergebase.json`, `-badbase`, `-nummergebase` | `pull-open-planned-ready.json` | `merge_base` removed, `base.sha` cut to 7 characters, `merge_base` a number |
| `pull-lessons.json`, `pull-lessons-none.json`, `pull-lessons-nosection.json` | `pull-395.json` | bodies with a `## Lessons` section of two items, `none`, and no section |
| `pull-open-planned-lbl388.json`, `-fixes`, `-fixes-ready` | `pull-open-planned.json` | head label `388-paved-road`; a body that says `Fixes #390` instead of `Closes` |
| `issue-390-is-pr.json` | `issue-390-merge-agent.json` | a non-null `pull_request` (Gitea serves a PR under issues/<n>) |
| `runs-push-only.json`, `runs-push-running.json`, `runs-push-failed.json` | `runs-395.json` | only the `push` run kept (succeeded), `in_progress`, and concluded `failure` |
| `pull-renovate-27-fixes.json`, `-fixes-open`, `-notes-table` | `pull-renovate-27.json` | `Fixes #12` in the release notes; an Update table only below the first `---` |
| `pull-files-docsrules.json`, `pull-open-plain-3.json` | `pull-files-395.json`, `pull-open-plain.json` | docs paths under rules, skills and agents directories; `changed_files` 3 |
| `pull-files-privateclaude.json`, `-exactskills`, `-claudelocal`, `-nestedreadme` | `pull-files-395.json` | lists of the same entry shape with other names |
| `status-407-success.json`, `issue-402-merge-agent.json` | `status-407-pending.json`, `issue-388.json` | the one status `success`; `number` 402 and a `Merge: agent` line |
| `user.json` | the `user` object of the comments | `GET user` was not captured |
| `issue-388-sections.json`, `-sections-moved`, `-dup`, `-unclosed`, `-nover` | `issue-388.json` | the body replaced by one with `## Plan` (holding a fenced `## Design`), `## Design` and `## Reference` and `content_version` 5; `moved` has another edit of the Plan and version 6 (the re-read after a 409); `dup` a second `## Design`; `unclosed` an unclosed fence at the end; `nover` has no `content_version` |
| `patch-issue-sections-201.json`, `-nover`, `-strver` | `patch-issue-201.json` | the PATCH answer (201 is real) with `content_version` 7; without it; as the string `"7"` |
| `pull-407-sections.json` | `pull-407-open.json` | the body replaced by one with `## What` and `## Lessons`, `content_version` 3 (the real one is 0: `devflow body pr` also runs on it) |
| `comment-8174.json` | `post-comment-201.json` | used as the GET of an issue comment (the real GET has the same keys), the body replaced by one with `## Notes` and `## Other` |
| `comment-8174-other-user.json`, `-issue-1388`, `-other-repo`, `-issue-suffix`, `-moved` | `comment-8174.json` | another author; `issue_url` of issue 1388, of another repository, and with a `/x` suffix; `moved` has another edit of `## Other` (the re-read before the PATCH) |
| `patch-comment-8174-200.json`, `patch-comment-1508-200.json` | `comment-8174.json`, `comment-1508-pr.json` | the PATCH answer of a comment (200 is real), assumed to be the comment with its new body; `devflow body --comment` prints its `html_url` |
| `repo-catopia-deskhud-example.json` | `repo-catopia-deskhud.json` | `html_url` host changed to `git.example.org`, the fixture origin's host |
| `repo-catopia-deskhud-other-host.json`, `-archived`, `-noissues`, `-wrongname` | `repo-catopia-deskhud-example.json` | `html_url` on `git.other.example`; `archived` true; `has_issues` false; `full_name` and `name` another repo |
| `post-issue-deskhud-201.json` | `post-issue-201.json` | `number` 23, `url` and `html_url` on `git.example.org` under catopia-deskhud, `repository` catopia-deskhud, `assignee` and `assignees` set to the trimmed user object (the real capture posted no assignee, so it has none) |
| `post-issue-deskhud-wrongrepo.json`, `-nonumber`, `-noassignee`, `-nover` | `post-issue-deskhud-201.json` | `repository.full_name` another repo; `number` removed; `assignee` and `assignees` null; `content_version` removed |
| `patch-issue-empty.txt`, `patch-issue-list.json` | none | a 201 PATCH answer that is empty, and one that is `[]` (assumed malformed answers) |
| `patch-issue-deskhud-201.json` | `patch-issue-201.json` | the board PATCH answer (201 is real, `projects` holds Workbench): `number`, URLs and `repository` as the deskhud POST |
| `issue-deskhud-23-sections.json` | `issue-388-sections.json` | `number` 23, URLs and `repository` of catopia-deskhud |
| `pulls-list-oldopen.json` | `pulls-list.json` | #335 (closed unmerged, `325-guard-worktree-to-be`) first, then a copy of it as an older open PR on the same branch: `number` 300, `state` open, `closed_at` null |
| `pulls-list-nobase.json` | `pulls-list.json` | #335 alone, with `base.label` and `base.ref` `324-parent-branch`, a branch the origin does not have (a stacked PR whose parent was merged and deleted) |
| `pulls-list-390.json` | `pull-390-merged.json` | the PR in a one-entry list, the answer of `pulls?state=all` for the clean cases' branch `390-harness-log` |
| `pulls-list-states.json` | `pulls-list.json`, `pull-open-planned.json` | the real list's #433 (merged) and #335 (closed unmerged) with the open stand-in `pull-open-planned.json` (`390-harness-log`) added first: one list with a PR in each state; no PR was open when the list was captured |
| `pulls-prs-p1.json`, `pulls-prs-p2.json` | `pulls-list-states.json`, `pulls-list.json` | two pages of one list for the `devflow prs` cases: #390 (open stand-in) and #433, then #432 and #335, each entry unchanged from those files (a real page holds 50; the page size doesn't matter to devflow, which reads to an empty page) |

The PATCH of a pull request answers 201, like an issue's (captured on PR 412), and devflow takes nothing else. The merge
call's answer (200, empty, assumed) is still to be captured when a PR merges.

Event names: the 50 most recent runs of this repo (2026-12-15) have only `pull_request` and `push`, fix-up pushes to
open PRs included; no `pull_request_sync`. devflow doesn't filter runs by event: any run of the commit counts.

## GitLab captures (`gitlab/`)

Fixtures for the `scripts/check-devflow-gitlab*.sh` suites, answered by `fake-glab`. Captured on 2026-12-22 with glab
1.130.0 (`glab api -i --hostname <host>`) from a private throwaway project made for it, fast-forward merges only. All
of them are real answers; none is a stand-in unless a row below says so. Anonymised: the project is `group/sub/project`
(the real one sits right under a user), the user `dev`, the host `gitlab.example.com`, and ids are renumbered. Trimmed
to the fields devflow may read; a diff's text is emptied.

| File | Capture |
|---|---|
| `hdr-<status>.txt` | the status line and two of the headers of an answer with that status. glab writes them to **stdout** before the body: the status line ends in LF, the headers and the blank line in CRLF, and the body has no final newline |
| `hdr-paged.txt` | the paging headers of `notes-p1.json`. Every list answer has `X-Next-Page`, blank on the last page |
| `user.json`, `project.json`, `project-404.json` | `GET user`, `GET projects/<encoded path>`, and one that doesn't exist |
| `issue-post.json`, `issue-get.json`, `issue-put.json`, `issue-close.json` | POST (201), GET, PUT of the description and of `state_event: close` (200). `web_url` ends in `/-/work_items/<n>`; there is no version field |
| `issue-404.json`, `issue-post-400.json` | an unknown issue; an empty title, whose `message` is an object |
| `note-post.json`, `note-put.json`, `note-get.json`, `note-404.json` | the status note: POST (201), PUT (200), GET. The server drops the body's final newline; a note has no URL field |
| `notes-get.json`, `notes-p1.json`, `notes-empty.json` | the notes of the issue: system notes are mixed in; its first page of two; past the last page |
| `mr-post.json`, `mr-get-fresh.json`, `mr-get-draft.json` | POST a `Draft:` MR (201; `detailed_merge_status` `preparing`, `changes_count` null), GET right after (`checking`), GET once settled (`draft_status`) |
| `mr-post-dup.json`, `mr-post-badsource.json`, `mr-post-badtarget.json`, `mr-404.json` | a second open MR of the branch (409, `message` is a list); an unknown source or target branch (400, `message` is an object); an unknown MR |
| `mr-put-desc.json`, `mr-undraft.json`, `mr-put-close.json` | PUT of the description, of the title without `Draft:`, and of `state_event: close` (200) |
| `mr-diffs.json`, `mr-diffs-empty.json` | the changed files, one a rename; past the last page |
| `mr-list.json`, `mr-list-src.json` | `merge_requests?state=all`: a merge request in each of opened and closed; and with the `source_branch` filter |
| `mr-note-post.json` | POST a note on an MR (201) |
| `mr-mergeable.json`, `mr-merge-200.json`, `mr-merged.json` | before, the answer of, and after `PUT .../merge` with the head's `sha`. After a fast-forward `merge_commit_sha` and `squash_commit_sha` are null and `sha` is what landed |
| `mr-merge-badsha.json`, `mr-merge-draft.json`, `mr-merge-diverged.json` | the merge refused: another `sha` (409), a draft (405), a target that moved (405, the same text as the draft's: only `detailed_merge_status` tells them apart) |
| `mr-diverged.json`, `mr-rebase-202.json`, `mr-rebasing.json`, `mr-rebased.json` | the target moved (`need_rebase`, `diverged_commits_count` 1); `PUT .../rebase` (202); the GET right after it; the GET once done. **Right after the 202 the MR still has the old `sha` with `rebase_in_progress` false**, so that field alone doesn't say the rebase is over |
| `mr-ci-success.json`, `mr-ci-failed.json`, `mr-ci-running.json`, `mr-ci-canceling.json`, `mr-ci-canceled.json` | a ready MR whose `head_pipeline` is in that state (`canceling` lasted 40 s on a cancelled job). The pipeline holds its own `sha` |
| `mr-ci-skipped.json`, `mr-ci-optional.json`, `mr-ci-manual.json` | the head commit says `[ci skip]` (`skipped`, from an MR pipeline: its `ref` is `refs/merge-requests/<n>/head`); the only job is manual and optional (`skipped` too); the only job is manual and required (`manual`: blocked) |
| `mr-ci-none.json` | a branch without a CI config: `head_pipeline` stays null |
| `mr-moved.json`, `mr-moved-stale.json`, `mr-moved-unchecked.json`, `mr-moved-ready.json` | a server rebase of an MR with a pipeline: before (`unchecked`, `diverged_commits_count` 1); the GET right after the 202 (**the old `sha` and `need_rebase`, but `diverged_commits_count` 0**); the new `sha`, whose own pipeline runs; settled |
| `mr-moved-merge.json`, `mr-moved-merged.json` | the answer of its merge and the GET after it |
| `mr-conflict.json`, `mr-conflict-error.json` | a rebase that conflicts: before, and the first GET after the 202, with `merge_error` set and the `sha` unchanged. A fast-forward project calls a conflict `need_rebase` too, so only the rebase tells |
| `mr-ci-filtered.json`, `pipelines-filtered.json`, `pipelines-none.json` | an MR whose last push made no pipeline (`workflow: rules`): `head_pipeline` is still the one of the commit before; `GET merge_requests/<n>/pipelines` of that MR (only the commit before's, one of the MR and one of the branch), and of an MR that has none |
| `mr-squash.json`, `mr-squash-merge.json` | an MR with its squash option on, and the answer of its merge with `squash: false`: it was squashed all the same, into `squash_commit_sha` |

The `mr-ci-*`, `mr-moved*`, `mr-squash*` and `mr-conflict*` files were captured on 2026-12-23, from one MR per state;
their `iid`, branch and title are renumbered to those of the other files, the shas are their own.

Not captured: `rebase_in_progress` true in a GET (polled without a pause, three rebases never showed it).

**Rebases** (probed on 2026-12-23): `merge_error` survives into the next rebase, with the same text when it fails
again; a push to the branch clears it. A pipeline of the new head usually showed up within 2 s of a push or a rebase,
but once `head_pipeline` was still the commit before's 15 s after a push, though the new one had existed since the
first second; `merge_requests/<n>/pipelines` says whether the head has one.

**Projects without CI** (read on public projects, 2026-12-23): with CI turned off `head_pipeline` is there and null, and
`merge_requests/<n>/pipelines` is `200 []`; the
field is missing only when the user may not see the pipelines. A merged results pipeline has the `ref`
`refs/merge-requests/<n>/merge` and the `sha` of a merge commit, not of the head.

**Quick actions** (probed on 2026-12-22 and 23 on the same project): a line `/title x` or `/close` in a note or a
description sent through the API (POST and PUT, issue and note) **runs** as a command and is dropped from the stored
text, and a note that is only a command answers 202 without an id. Commands also run in upper case (`/TITLE x`);
`/label ~nosuch` was dropped from the text, while an unknown `/nosuchcommand foo` was kept. Nothing ran inside a ` ```
` or `~~~` fence, a 4-space indented block, an HTML comment, a `<pre>` block, a blockquote, a list item or a multi-line
code span, and `/usr/bin/env ...` (a slash after the word) is kept as text. A fence that only looks closed stops
nothing: the command ran in `- a`, blank, an indented ` ``` `, `/title x`, an indented ` ``` ` (the unindented line
ends the list item), and after a ` ``` ` inside an HTML comment or a `<p>` block. GitLab deletes every CR first, so
`/\rtitle x` ran too. A title keeps its line breaks. devflow therefore refuses every line matching `^
{0,3}/[A-Za-z_]+(\s|$)`, fenced or not, once the CRs are gone. Parallel notes with commands on one issue can answer 409
`Resource lock`.

**Closing references** (probed on 2026-12-23 with `GET .../merge_requests/<n>/closes_issues`): `Implements #3`,
`Closing #3, #5 and #6`, `Fixes issue #3`, `Resolving issues #3, #5`, `Implementing: #3` and `Closes #3 #5` close every
issue they name; `Closes` with the reference on the next line closes none.

### GitLab stand-ins

Variants the suites derive from the captures each time they run (`vary` in `devflow-gitlab-lib.sh`, written to the
suite's build directory), so they can't drift from them.

| File | Derived from | How |
|---|---|---|
| `issue-closed.json`, `issue-weird.json` | `issue-get.json` | `state` `closed`; an unknown one |
| `issue-elsewhere.json` | `issue-get.json` | `web_url` on another host |
| `issue-moved.json`, `issue-moved2.json` | `issue-get.json` | a line added to the description, as another session's edit would; a second one |
| `issue-moved-put.json` | `issue-get.json` | the description after the recomputed edit: the new text and the added line |
| `project-archived.json`, `project-develop.json`, `project-badbranch.json`, `project-noissues.json` | `project.json` | `archived`; `default_branch` `develop` and one that fails the allowlist; issues off |
| `other-archived.json`, `other-noissues.json`, `other-disabled.json`, `other-host.json` | `project.json` | the path `group/other`, and archived, issues off, `issues_access_level` `disabled`, `web_url` on another host |
| `user-bad.json` | `user.json` | a login with a space |
| `status-system-note.json`, `status-other-note.json` | `notes-get.json` | the status note marked `system`; by another author |
| `notes-first.json` | `notes-p1.json` | without the status note, so that it is on the second page |
| `note-same.json`, `note-changed.json` | `note-get.json` | the body the edit would give; a line added |
| `note-other-user.json`, `note-system.json`, `note-elsewhere.json`, `note-of-an-mr.json` | `note-get.json` | another author, `system`, another `noteable_iid`, another `noteable_type` |
| `issue-unassigned.json`, `issue-other-ref.json`, `issue-no-iid.json` | `issue-post.json` | no assignee; `references.full` of another project; no `iid` |
| `mr-no-iid.json` | `mr-post.json` | no `iid` |
| `mr-edited.json`, `mr-filed.json` | `mr-get-fresh.json` | the description after the edit: a section changed; a `Filed:` line added |
| `mr-list-merged.json` | `mr-list.json` | the newest MR `merged` |
| `mr-list-fork.json`, `mr-list-locked.json`, `mr-list-weird.json` | `mr-list-src.json` | another `source_project_id`; `state` `locked`; an unknown one |
| `issue-title.json`, `issue-slash.json` | `issue-get.json` | a title holding a line break and a command; a criterion starting with a slash word |
| `mr-ci-<status>.json`, `mr-ci-weird.json`, `mr-ci-nofield.json`, `mr-ci-nopipe.json` | `mr-ci-success.json` | another status of the pipeline: those GitLab documents and no capture has (`created`, `pending`, ...), and an unknown one; no `head_pipeline` field; a null one |
| `mr-ci-other-<status>.json`, `mr-ci-earlier.json` | `mr-ci-<status>.json` | the pipeline's `sha` is another commit's |
| `mr-ci-result-merge.json`, `mr-ci-result-train.json` | `mr-ci-success.json` | a merged results pipeline: another `sha`, and the `ref` seen on a public project (`merge`), or of a merge train (from GitLab's docs) |
| `mr-ok.json`, `mr-draft.json`, `mr-checking.json`, `mr-<status>.json`, `mr-landed.json`, `mr-locked.json` | `mr-ci-success.json` | a body that says `Merge: agent`, and another `detailed_merge_status`, `state` or title |
| `mr-files-many.json`, `mr-files-null.json`, `mr-nocount.json`, `mr-pushed.json` | `mr-ci-success.json` | `changes_count` `1000+` (from GitLab's docs) and null; no `diverged_commits_count`; another `sha` |
| `mr-fork.json`, `mr-release.json`, `mr-back.json`, `mr-back-moved.json` | `mr-ci-success.json` | another `source_project_id`; the source branch `release`, and a merge-back branch, its target moved |
| `mr-need-rebase.json`, `mr-old-error.json`, `mr-new-error.json` | `mr-moved.json`, `mr-conflict-error.json` | settled as `need_rebase`; the `sha` of `mr-moved.json`, with the same `merge_error` or another |
| `project-merge.json`, `project-semi.json`, `project-nomethod.json`, `project-squash.json` | `project.json` | another `merge_method`, or none; `squash_option` `always` |
| `mr-diffs-code.json`, `mr-diffs-nopath.json`, `mr-diffs-one.json` | `mr-diffs.json` | a path that is no docs path; no path; one file less |
| `mr-earlier.json`, `mr-nopipe.json`, `mr-skipped.json` | `mr-ci-success.json` | the pipeline is another commit's, null or skipped |
| `pipelines-head.json`, `pipelines-*-head.json` | `pipelines-filtered.json` | the newest pipeline's `sha` is the head's |
| `pipelines-merge.json`, `pipelines-train.json` | `pipelines-filtered.json` | one pipeline, of a merged result |
| `mr-squash-unsaid.json` | `mr-ci-success.json` | no `squash_on_merge` |
| `merge-follow*.json` | `mr-ci-success.json`, `mr-moved.json`, `mr-moved-unchecked.json` | the `sha` is the test repository's own commit, before and after a rebase |
| `issue-ask.json`, `notes-merged.json` | `issue-get.json`, `notes-get.json` | `Merge: ask` in the plan; the status note with its `merged as` line |
| `clean-*.json`, `prune-*.json` | `mr-list-src.json` | the MR of the branch in another `state`, from a fork, or with the branch's own tip as its `sha` |

The suite also wraps `fake-glab` for what a route can't say: a 200 with exit 1, and a list without `X-Next-Page`.
