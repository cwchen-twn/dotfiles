# flow fixtures

Fixtures for `scripts/check-flow.sh`, which runs `home/dot_local/bin/executable_flow` against `fake-tea` (a fake
`tea api` that answers from these files, logs each request and fails with exit 99 on one it has no route for).

## Real captures

Captured on 2026-12-15 from the self-hosted Gitea 1.27.0 with tea 0.16.0 (`tea api`, with `-i` where a header file
exists), then trimmed. Field names and values are the server's. Trimming: the user objects keep only `id`, `login`,
`login_name`, `full_name`, `html_url` and `username` (the email, avatar, location, website and login times are
dropped, because this repo is public); a body is cut to the part flow reads; repository objects are dropped from the
PR and the runs.

| File | Capture |
|---|---|
| `issue-388.json` | GET issue 388, with `projects` and `content_version`; the body is cut to its criteria |
| `comments-390.json` | GET comments of issue 390, a status comment written by hand (no flow marker) |
| `comments-empty.json` | GET comments of an issue with none |
| `patch-issue-201.json` | PATCH an issue: **201 Created** (a comment PATCH answers 200), the body cut like `issue-388.json` |
| `issue-408.json`, `patch-issue-408-201.json` | `flow body issue 408 --section "## Details"` on the real issue: its GET (`content_version` 0) and its PATCH (**201**, `content_version` 1); the body is cut to `## Details` and what follows |
| `post-comment-201.json` | POST a comment: 201 |
| `err-404.json` | the 404 body (`tea api` exits 0 on it) |
| `err-409-content-version.json` | the 409 of a stale `content_version` (the swagger says 412) |
| `hdr-409.txt`, `hdr-201.txt` | the `tea api -i` stderr of those two responses, headers cut to the ones without tokens |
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

`pull-395.json` is the PR as read after a merge and `status-395.json` the CI that passed on the head commit (the head
sha equals the merge commit: a fast-forward); `runs-395.json` is the run list with two runs.

## Stand-ins

Not captured from the server; each is derived by hand from a real capture above and must be replaced by a real one
before the PR is ready (the brief lists what is still to capture):

| File | Derived from | How |
|---|---|---|
| `issue-388-noboard.json` | `issue-388.json` | `projects` emptied |
| `issue-388-closed.json` | `issue-388.json` | `state` set to `closed` |
| `comments-flow.json` | `comments-390.json` | the body replaced by one in the shape flow writes (marker first line, three criteria, a log) |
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
| `err-405-merge.json` | `err-404.json` | the 404 body shape with a message of our own, for the 405 of a moved target (not captured); a 409 reuses `err-409-content-version.json` |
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
| `pull-407-sections.json` | `pull-407-open.json` | the body replaced by one with `## What` and `## Lessons`, `content_version` 3 (the real one is 0: `flow body pr` also runs on it) |
| `patch-pull-407-201.json` | `pull-407-open.json` | the PATCH answer of a pull request, **not captured**: assumed to answer like an issue's, with `content_version` 4. To be replaced by the capture of this PR's own body edit |
| `comment-8174.json` | `post-comment-201.json` | used as the GET of an issue comment (the GET was not captured; the shape is the POST answer's), the body replaced by one with `## Notes` and `## Other` |
| `comment-8174-other-user.json`, `-issue-1388`, `-other-repo`, `-issue-suffix`, `-moved` | `comment-8174.json` | another author; `issue_url` of issue 1388, of another repository, and with a `/x` suffix; `moved` has another edit of `## Other` (the re-read before the PATCH) |
| `comment-9001-pr.json` | `comment-8174.json` | a comment of a pull request, **not captured**: assumed to be the mirror image of an issue's (`issue_url` empty, `pull_request_url` ending `/pulls/407`, id 9001). To be replaced by the capture of a comment on this PR |
| `patch-comment-8174-200.json`, `patch-comment-9001-200.json` | `comment-8174.json`, `comment-9001-pr.json` | the PATCH answer of a comment (200 is real), assumed to be the comment with its new body; `flow body --comment` prints its `html_url` |

The PATCH of a pull request (dropping `WIP:`, recording `Filed:`) answers like an issue's (201) in these fixtures, and
flow tolerates 200 or 201 there until a capture says which. The merge call's answer (200, empty, assumed) and the
PATCH of a pull request are still to be captured when this PR merges.

Event names: the 50 most recent runs of this repo (2026-12-15) have only `pull_request` and `push`, fix-up pushes to
open PRs included; no `pull_request_sync`. flow doesn't filter runs by event: any run of the commit counts.
