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
| `post-comment-201.json` | POST a comment: 201 |
| `err-404.json` | the 404 body (`tea api` exits 0 on it) |
| `err-409-content-version.json` | the 409 of a stale `content_version` (the swagger says 412) |
| `hdr-409.txt`, `hdr-201.txt` | the `tea api -i` stderr of those two responses, headers cut to the ones without tokens |
| `pull-395.json` | GET a merged PR: `head.ref` is `refs/pull/395/head`, the branch only in `head.label` |
| `status-395.json` | the combined commit status with both `(pull_request)` and `(push)` contexts |
| `runs-395.json` | `actions/runs?head_sha=` |

The last three are not used by `start` and `status`; the later commands' cases use them.

## Stand-ins

Not captured from the server; each is derived by hand from a real capture above and must be replaced by a real one
before the PR is ready (the brief lists what is still to capture):

| File | Derived from | How |
|---|---|---|
| `issue-388-noboard.json` | `issue-388.json` | `projects` emptied |
| `issue-388-closed.json` | `issue-388.json` | `state` set to `closed` |
| `comments-flow.json` | `comments-390.json` | the body replaced by one in the shape flow writes (marker first line, three criteria, a log) |
| `comments-flow-other-user.json` | `comments-flow.json` | another author |
| `patch-comment-200.json` | `post-comment-201.json` | the PATCH answer of a comment is assumed to be the comment |
| `user.json` | the `user` object of the comments | `GET user` was not captured |

No fixture for a PATCH of an issue's `projects`, an open `WIP:` PR, a pending status, a PR create or a merge exists
yet: a test that needs one routes the nearest real answer (`issue-388.json` for the PATCH) and says so here.

- The PATCH of `projects` answers with `issue-388.json`, a stand-in: the real answer to a PATCH of an issue was not
  captured.
