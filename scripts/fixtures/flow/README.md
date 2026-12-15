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
| `post-comment-201.json` | POST a comment: 201 |
| `err-404.json` | the 404 body (`tea api` exits 0 on it) |
| `err-409-content-version.json` | the 409 of a stale `content_version` (the swagger says 412) |
| `hdr-409.txt`, `hdr-201.txt` | the `tea api -i` stderr of those two responses, headers cut to the ones without tokens |
| `pull-395.json` | GET a merged PR: `head.ref` is `refs/pull/395/head`, the branch only in `head.label` |
| `status-395.json` | the combined commit status with both `(pull_request)` and `(push)` contexts |
| `runs-395.json` | `actions/runs?head_sha=` |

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
| `pull-open-planned.json`, `pull-open-planned-ready.json`, `pull-open-planned-notmergeable.json`, `pull-open-planned-moved.json` | `pull-395.json` | an open PR: `state` open, not merged, `head.label` `390-harness-log`, a body with the line `Merge: agent (agreed in plan)`; the WIP variant has `WIP:` in the title and `mergeable` false (as Gitea reads a draft), the ready one `mergeable` true; `moved` has another head sha. A real open WIP PR is still to capture |
| `pull-open-plain.json`, `pull-open-plain-ready.json` | `pull-395.json` | the same without the `Merge:` line |
| `pull-open-renovate.json`, `pull-open-renovate-major.json` | `pull-395.json` | `head.label` `renovate/...`, a title that says `(minor)` or `(major)`; how Renovate marks a bump here is not captured |
| `pull-open-mergeback.json`, `pull-open-badlabel.json` | `pull-395.json` | `head.label` `release` (a merge-back PR) and `390-x;id` |
| `post-pull-201.json`, `post-pull-201-nonumber.json` | `pull-395.json` | the answer of `POST pulls` (201 assumed; the request is not captured), with and without `number` |
| `pull-files-docs.json`, `pull-files-agents.json`, `pull-files-code.json` | none | `GET pulls/<n>/files`: a list of `{filename, status}` written by hand; only `filename` is read |
| `status-pending.json`, `status-failure.json` | `status-395.json` | `total_count` 0 and no statuses (runs queued), and `failure` on the `(pull_request)` context |
| `runs-empty.json` | `runs-395.json` | `total_count` 0, no runs |
| `merge-200.txt` | none | the empty 200 answer of the merge call (assumed) |
| `err-405-merge.json` | `err-404.json` | the 404 body shape with a message of our own, for the 405 of a moved target (not captured); a 409 reuses `err-409-content-version.json` |
| `pull-lessons.json`, `pull-lessons-none.json`, `pull-lessons-nosection.json` | `pull-395.json` | bodies with a `## Lessons` section of two items, `none`, and no section |
| `user.json` | the `user` object of the comments | `GET user` was not captured |

The PATCH of a pull request (dropping `WIP:`, recording `Filed:`) answers like an issue's (201) in these fixtures, and
flow tolerates 200 or 201 there until a capture says which. The merge, the draft PR create and the pending status are
to be captured from this PR's own life.
