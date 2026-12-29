#!/usr/bin/env bash
# devflow lessons, body, issue, --repo and prs: the commands that read and write bodies, and another repo's.
# Part of `make test/devflow`.
#   scripts/check-devflow-body.sh [path to devflow]
# shellcheck disable=SC2016,SC2053 # the fragments hold literal backticks and $, and the expected last line is a glob
set -euo pipefail

# shellcheck source=scripts/devflow-tea-lib.sh
. "$(dirname "$0")/devflow-tea-lib.sh"

# ---- lessons ----
mk lessons-list
ROUTES="GET $o/pulls/390 200 pull-lessons.json"
t lessons-list 0 '[{"n": 1, "text": "First lesson, continued on a second line."}, {"n": 2, "text": "Second lesson"}]' "$q_pull" -- lessons 390

mk lessons-none
ROUTES="GET $o/pulls/390 200 pull-lessons-none.json"
t lessons-none 0 '[]' "$q_pull" -- lessons 390

mk lessons-nosection
ROUTES="GET $o/pulls/390 200 pull-lessons-nosection.json"
t lessons-nosection 1 "devflow: PR 390 has no ## Lessons section" "$q_pull" -- lessons 390

mk lessons-filed
ROUTES="GET $o/pulls/390 200 pull-lessons.json
PATCH $o/pulls/390 201 pull-lessons.json"
LOGHAS=('Filed: cwchen-twn/dotfiles#123, cwchen-twn/dotfiles#124' '- Second lesson\n\nFiled:' '## Before merge' '"content_version":2')
t lessons-filed 0 "Filed: cwchen-twn/dotfiles#123, cwchen-twn/dotfiles#124" "$q_pull
PATCH $o/pulls/390" -- lessons 390 --filed cwchen-twn/dotfiles#123 cwchen-twn/dotfiles#124

mk lessons-filed-bad
ROUTES="GET $o/pulls/390 200 pull-lessons.json"
t lessons-filed-bad 2 "devflow: 'x;id' is not <owner>/<repo>#<n>" "$q_pull" -- lessons 390 --filed 'x;id'

mk lessons-filed-409
ROUTES="GET $o/pulls/390 200 pull-lessons.json
PATCH $o/pulls/390 409 err-409-content-version.json"
t lessons-filed-409 1 "devflow: PATCH $o/pulls/390: HTTP 409: the issue is already changed" "$q_pull
PATCH $o/pulls/390
$q_pull
PATCH $o/pulls/390" -- lessons 390 --filed a/b#1

# ---- body ----
# The request bodies are checked whole (EXACT): the fake tea logs them as JSON with sorted keys. Text in them is the
# JSON form, so a newline is a backslash and n.
infile() { printf '%b' "$2" >"$fx/$1/in.md"; } # infile <case> <text, escapes expanded>: the case's --from file
pq="GET $o/pulls/407"
iq="GET $o/issues/388"
ip="PATCH $o/issues/388"
cq="GET $o/issues/comments/8174"
cp="PATCH $o/issues/comments/8174"
b_head='## Plan\n\nthe plan\n\n```md\n## Design\n```\n\n'
b_old='## Design\n\nold design\n\n'
b_new='## Design\n\nnew design\n\n'
b_ref='## Reference\n\nref\n'
r_isec="GET $o/issues/388 200 issue-388-sections.json"
r_ipatch="PATCH $o/issues/388 201 patch-issue-sections-201.json"

mk body-replace
infile body-replace '## Design\n\nnew design\n'
ROUTES="$r_isec
$r_ipatch"
EXACT="$iq
$ip {\"body\":\"$b_head$b_new$b_ref\",\"content_version\":5}"
t body-replace 0 7 "$iq
$ip" -- body issue 388 --section '## Design' --from "$fx/body-replace/in.md"

mk body-append
infile body-append '## Added\n\nadded text\n'
ROUTES="$r_isec
$r_ipatch"
EXACT="$iq
$ip {\"body\":\"$b_head$b_old## Added\n\nadded text\n\n$b_ref\",\"content_version\":5}"
t body-append 0 7 "$iq
$ip" -- body issue 388 --section '## Added' --from "$fx/body-append/in.md"

mk body-fenced-heading-is-not-a-section
infile body-fenced-heading-is-not-a-section '## Plan\n\nnew plan\n'
ROUTES="$r_isec
$r_ipatch"
EXACT="$iq
$ip {\"body\":\"## Plan\n\nnew plan\n\n$b_old$b_ref\",\"content_version\":5}"
t body-fenced-heading-is-not-a-section 0 7 "$iq
$ip" -- body issue 388 --section '## Plan' --from "$fx/body-fenced-heading-is-not-a-section/in.md"

mk body-stdin
printf '## Design\n\nnew design\n' >"$fx/body-stdin/in.md"
STDIN=$fx/body-stdin/in.md
ROUTES="$r_isec
$r_ipatch"
EXACT="$iq
$ip {\"body\":\"$b_head$b_new$b_ref\",\"content_version\":5}"
t body-stdin 0 7 "$iq
$ip" -- body issue 388 --section '## Design' --from -

mk body-nochange
infile body-nochange '## Design\n\nold design\n'
ROUTES="$r_isec"
EXACT="$iq"
t body-nochange 0 5 "$iq" -- body issue 388 --section '## Design' --from "$fx/body-nochange/in.md"

mk body-issue-real
infile body-issue-real '## Details\n\nthe real capture, its section replaced\n'
ROUTES="GET $o/issues/408 200 issue-408.json
PATCH $o/issues/408 201 patch-issue-408-201.json"
LOGHAS=('"content_version":0' '{"body":"## Details\n\nthe real capture, its section replaced\n\n## Challenge\n')
t body-issue-real 0 1 "GET $o/issues/408
PATCH $o/issues/408" -- body issue 408 --section '## Details' --from "$fx/body-issue-real/in.md"

mk body-pr-replace
infile body-pr-replace '## Lessons\n\n- a lesson\n'
ROUTES="GET $o/pulls/407 200 pull-407-sections.json
PATCH $o/pulls/407 201 patch-pull-412-201.json"
EXACT="$pq
PATCH $o/pulls/407 {\"body\":\"Closes #402\n\n## What\n\nsix words changed here\n\n## Lessons\n\n- a lesson\n\",\"content_version\":3}"
t body-pr-replace 0 1 "$pq
PATCH $o/pulls/407" -- body pr 407 --section '## Lessons' --from "$fx/body-pr-replace/in.md"

mk body-pr-append
infile body-pr-append '## Notes\n\nnote\n'
ROUTES="GET $o/pulls/407 200 pull-407-sections.json
PATCH $o/pulls/407 201 patch-pull-412-201.json"
EXACT="$pq
PATCH $o/pulls/407 {\"body\":\"Closes #402\n\n## What\n\nsix words changed here\n\n## Lessons\n\nnone\n\n## Notes\n\nnote\n\",\"content_version\":3}"
t body-pr-append 0 1 "$pq
PATCH $o/pulls/407" -- body pr 407 --section '## Notes' --from "$fx/body-pr-append/in.md"

mk body-pr-real
infile body-pr-real '## What\n\nthe real capture, its body replaced\n'
ROUTES="GET $o/pulls/407 200 pull-407-open.json
PATCH $o/pulls/407 201 patch-pull-412-201.json"
EXACT="$pq
PATCH $o/pulls/407 {\"body\":\"Closes #402\n\nMerge: agent (agreed in plan)\n\n## What\n\nthe real capture, its body replaced\n\",\"content_version\":0}"
t body-pr-real 0 1 "$pq
PATCH $o/pulls/407" -- body pr 407 --section '## What' --from "$fx/body-pr-real/in.md"

# the real PR of this command, its body edited by the command itself
mk body-pr-412
infile body-pr-412 '## Testing done\n\nthe real capture, its section replaced\n'
ROUTES="GET $o/pulls/412 200 pull-412.json
PATCH $o/pulls/412 201 patch-pull-412-201.json"
LOGHAS=('"content_version":0' '{"body":"## Testing done\n\nthe real capture, its section replaced\n\n## Lessons\n')
t body-pr-412 0 1 "GET $o/pulls/412
PATCH $o/pulls/412" -- body pr 412 --section '## Testing done' --from "$fx/body-pr-412/in.md"

mk body-pr-200
infile body-pr-200 '## Testing done\n\ntext\n'
ROUTES="GET $o/pulls/412 200 pull-412.json
PATCH $o/pulls/412 200 patch-pull-412-201.json"
t body-pr-200 1 "devflow: PATCH $o/pulls/412: HTTP 200" "GET $o/pulls/412
PATCH $o/pulls/412" -- body pr 412 --section '## Testing done' --from "$fx/body-pr-200/in.md"

# a 409: the retry is built from the re-read body and version (the second answer for the same GET), not the first
mk body-409-ok
infile body-409-ok '## Design\n\nnew design\n'
ROUTES="$r_isec
GET $o/issues/388 200 issue-388-sections-moved.json
PATCH $o/issues/388 409 err-409-content-version.json
$r_ipatch"
EXACT="$iq
$ip {\"body\":\"$b_head$b_new$b_ref\",\"content_version\":5}
$iq
$ip {\"body\":\"## Plan\n\nthe plan, edited by another session\n\n\`\`\`md\n## Design\n\`\`\`\n\n$b_new$b_ref\",\"content_version\":6}"
t body-409-ok 0 7 "$iq
$ip
$iq
$ip" -- body issue 388 --section '## Design' --from "$fx/body-409-ok/in.md"

mk body-409-twice
infile body-409-twice '## Design\n\nnew design\n'
ROUTES="$r_isec
PATCH $o/issues/388 409 err-409-content-version.json"
t body-409-twice 1 "devflow: PATCH $o/issues/388: HTTP 409: the issue is already changed" "$iq
$ip
$iq
$ip" -- body issue 388 --section '## Design' --from "$fx/body-409-twice/in.md"

mk body-409-then-dup
infile body-409-then-dup '## Design\n\nnew design\n'
ROUTES="$r_isec
GET $o/issues/388 200 issue-388-dup.json
PATCH $o/issues/388 409 err-409-content-version.json"
t body-409-then-dup 1 "devflow: issue 388 has the heading '## Design' more than once" "$iq
$ip
$iq" -- body issue 388 --section '## Design' --from "$fx/body-409-then-dup/in.md"

mk body-404
infile body-404 '## Design\n\nnew design\n'
ROUTES="GET $o/issues/388 404 err-404.json"
t body-404 1 "devflow: GET $o/issues/388: HTTP 404: not found" "$iq" -- body issue 388 --section '## Design' --from "$fx/body-404/in.md"

mk body-dup-heading
infile body-dup-heading '## Design\n\nnew design\n'
ROUTES="GET $o/issues/388 200 issue-388-dup.json"
t body-dup-heading 1 "devflow: issue 388 has the heading '## Design' more than once" "$iq" -- body issue 388 --section '## Design' --from "$fx/body-dup-heading/in.md"

mk body-unclosed-target
infile body-unclosed-target '## Design\n\nnew design\n'
ROUTES="GET $o/issues/388 200 issue-388-unclosed.json"
t body-unclosed-target 1 "devflow: issue 388 has an unclosed fenced block: its section ends can't be trusted" "$iq" -- body issue 388 --section '## Design' --from "$fx/body-unclosed-target/in.md"

# devflow merge acts on the plan's Merge: line, so devflow body (allowed without a prompt) never writes one
mk body-merge-line
infile body-merge-line '## Plan\n\nnew plan\n\nMerge: agent (low risk)\n'
ROUTES="$r_isec"
t body-merge-line 1 "devflow: the edit would add, change or drop a 'Merge:' or attribution line of issue 388: *" "$iq" -- body issue 388 --section '## Plan' --from "$fx/body-merge-line/in.md"

mk body-patch-nover
infile body-patch-nover '## Design\n\nnew design\n'
ROUTES="$r_isec
PATCH $o/issues/388 201 patch-issue-nover-201.json"
t body-patch-nover 1 "devflow: issue 388: the answer has no integer content_version" "$iq
$ip" -- body issue 388 --section '## Design' --from "$fx/body-patch-nover/in.md"

mk body-patch-strver
infile body-patch-strver '## Design\n\nnew design\n'
ROUTES="$r_isec
PATCH $o/issues/388 201 patch-issue-strver-201.json"
t body-patch-strver 1 "devflow: issue 388: the answer has no integer content_version" "$iq
$ip" -- body issue 388 --section '## Design' --from "$fx/body-patch-strver/in.md"

mk body-read-nover
infile body-read-nover '## Design\n\nnew design\n'
ROUTES="GET $o/issues/388 200 issue-388-nover.json"
t body-read-nover 1 "devflow: issues/388: the answer has no integer content_version" "$iq" -- body issue 388 --section '## Design' --from "$fx/body-read-nover/in.md"

# refusals of the input: nothing is requested at all
refuse() { # refuse <case> <message> <printf format of the input> <devflow args after --section>
    mk "$1"
    infile "$1" "$3"
    ROUTES=""
    t "$1" 1 "devflow: $2" "" -- body issue 388 --section '## Design' --from "$fx/$1/in.md"
}
refuse body-empty "the input is empty" ''
refuse body-blank "the input is empty" ' \n\n\t\n'
refuse body-mismatch "the first line of the input is '## Other', not the --section heading '## Design'" '## Other\n\ntext\n'
refuse body-leading-blank "the first line of the input is '', not the --section heading '## Design'" '\n## Design\n\ntext\n'
refuse body-prefix-heading "the first line of the input is '## Design notes', not the --section heading '## Design'" '## Design notes\n\ntext\n'
refuse body-heading-only "the input is only the heading: there is no text under it" '## Design\n\n\n'
refuse body-two-sections "the input holds another heading of level 1 or 2 outside a fence: one section per call" '## Design\n\ntext\n\n## Other\n\nmore\n'
refuse body-level-one "the input holds another heading of level 1 or 2 outside a fence: one section per call" '## Design\n\ntext\n\n# Top\n'
refuse body-unclosed-input "the input has an unclosed fenced block" '## Design\n\n```\ntext\n'
mk body-fenced-input-ok
infile body-fenced-input-ok '## Design\n\n```md\n## Inside\n```\n\n### Sub\n\ntext\n'
ROUTES="$r_isec
$r_ipatch"
EXACT="$iq
$ip {\"body\":\"$b_head## Design\n\n\`\`\`md\n## Inside\n\`\`\`\n\n### Sub\n\ntext\n\n$b_ref\",\"content_version\":5}"
t body-fenced-input-ok 0 7 "$iq
$ip" -- body issue 388 --section '## Design' --from "$fx/body-fenced-input-ok/in.md"

mk body-missing-file
ROUTES=""
t body-missing-file 1 "devflow: --from $fx/body-missing-file/nope.md: [Errno 2] No such file or directory: '$fx/body-missing-file/nope.md'" "" -- body issue 388 --section '## Design' --from "$fx/body-missing-file/nope.md"

for sec in '### Design' 'Design' '## ' '##Design' '## Design ' $'## Design\n## Two'; do
    n=body-section-$(printf '%s' "$sec" | tr -c 'A-Za-z0-9' '_')
    mk "$n"
    infile "$n" '## Design\n\ntext\n'
    ROUTES=""
    t "$n" 2 "devflow: --section * is not one level 2 heading line*" "" -- body issue 388 --section "$sec" --from "$fx/$n/in.md"
done

# a comment: the user, the comment's own URL, and only the body in the PATCH (no content_version)
r_user="GET user 200 user.json"
r_c="GET $o/issues/comments/8174 200 comment-8174.json"
r_cp="PATCH $o/issues/comments/8174 200 patch-comment-8174-200.json"
curl8174=https://git.chenantunez.com/cwchen-twn/dotfiles/issues/388#issuecomment-8174

mk body-comment-replace
infile body-comment-replace '## Notes\n\nnew notes\n'
ROUTES="$r_user
$r_c
$r_cp"
EXACT="GET user
$cq
$cq
$cp {\"body\":\"intro\n\n## Notes\n\nnew notes\n\n## Other\n\nkeep\n\"}"
t body-comment-replace 0 "$curl8174" "GET user
$cq
$cq
$cp" -- body issue 388 --comment 8174 --section '## Notes' --from "$fx/body-comment-replace/in.md"

mk body-comment-append
infile body-comment-append '## Added\n\nmore\n'
ROUTES="$r_user
$r_c
$r_cp"
EXACT="GET user
$cq
$cq
$cp {\"body\":\"intro\n\n## Notes\n\nold notes\n\n## Other\n\nkeep\n\n## Added\n\nmore\n\"}"
t body-comment-append 0 "$curl8174" "GET user
$cq
$cq
$cp" -- body issue 388 --comment 8174 --section '## Added' --from "$fx/body-comment-append/in.md"

# another session edits the comment between the two reads: nothing is written
mk body-comment-moved
infile body-comment-moved '## Notes\n\nnew notes\n'
ROUTES="$r_user
$r_c
GET $o/issues/comments/8174 200 comment-8174-moved.json"
t body-comment-moved 1 "devflow: comment 8174 changed while it was being edited: run it again" "GET user
$cq
$cq" -- body issue 388 --comment 8174 --section '## Notes' --from "$fx/body-comment-moved/in.md"

mk body-comment-nochange
infile body-comment-nochange '## Notes\n\nold notes\n'
ROUTES="$r_user
$r_c"
t body-comment-nochange 0 "$curl8174" "GET user
$cq" -- body issue 388 --comment 8174 --section '## Notes' --from "$fx/body-comment-nochange/in.md"

mk body-comment-pr
infile body-comment-pr '## Notes\n\nnew notes\n'
ROUTES="$r_user
GET $o/issues/comments/1508 200 comment-1508-pr.json
PATCH $o/issues/comments/1508 200 patch-comment-1508-200.json"
LOGHAS=('(it was detected twice).\n\n## Notes\n\nnew notes"}')
t body-comment-pr 0 "https://git.chenantunez.com/cwchen-twn/dotfiles/pulls/22#issuecomment-1508" "GET user
GET $o/issues/comments/1508
GET $o/issues/comments/1508
PATCH $o/issues/comments/1508" -- body pr 22 --comment 1508 --section '## Notes' --from "$fx/body-comment-pr/in.md"

refuse_comment() { # refuse_comment <case> <comment fixture> <message> <kind> <number> [id]
    mk "$1"
    infile "$1" '## Notes\n\nnew notes\n'
    ROUTES="$r_user
GET $o/issues/comments/${6:-8174} 200 $2"
    t "$1" 1 "devflow: $3" "GET user
GET $o/issues/comments/${6:-8174}" -- body "$4" "$5" --comment "${6:-8174}" --section '## Notes' --from "$fx/$1/in.md"
}
refuse_comment body-comment-other-user comment-8174-other-user.json "comment 8174 was not written by cwchen-twn" issue 388
refuse_comment body-comment-other-issue comment-8174.json "comment 8174 does not belong to issue 1388" issue 1388
refuse_comment body-comment-longer-number comment-8174-issue-1388.json "comment 8174 does not belong to issue 388" issue 388
refuse_comment body-comment-other-repo comment-8174-other-repo.json "comment 8174 does not belong to issue 388" issue 388
refuse_comment body-comment-url-suffix comment-8174-issue-suffix.json "comment 8174 does not belong to issue 388" issue 388
refuse_comment body-comment-of-a-pr-as-issue comment-1508-pr.json "comment 1508 does not belong to issue 22" issue 22 1508
refuse_comment body-comment-of-an-issue-as-pr comment-8174.json "comment 8174 does not belong to pr 407" pr 407
refuse_comment body-comment-id-differs comment-8174.json "comment 8175 does not belong to issue 388" issue 388 8175

# usage errors: nothing is requested
usage() { # usage <case> <message glob> <devflow args>
    local n=$1 m=$2
    shift 2
    mk "$n"
    ROUTES=""
    t "$n" 2 "$m" "" -- "$@"
}
usage body-usage-zero "devflow: the issue or PR number must be positive" body issue 0 --section '## Design' --from x
usage body-usage-comment-zero "devflow: the comment id must be positive" body issue 388 --comment 0 --section '## Design' --from x
usage body-usage-kind "devflow body: error: argument kind: invalid choice*" body epic 388 --section '## Design' --from x
usage body-usage-abbrev "devflow body: error: the following arguments are required: --from" body issue 388 --section '## Design' --fro x
usage body-usage-nofrom "devflow body: error: the following arguments are required: --from" body issue 388 --section '## Design'

# ---- another repo: `devflow issue` and --repo (#427) ----
d=repos/cwchen-twn/catopia-deskhud
rq="GET $d"
r_repo="GET $d 200 repo-catopia-deskhud-example.json"
r_prepo="POST $d/issues 201 post-issue-deskhud-201.json"
r_patch="PATCH $d/issues/23 201 patch-issue-deskhud-201.json"
nowrite() { # nowrite <case>: the case's request log holds no POST, PATCH, PUT or DELETE
    if grep -qE '^(POST|PATCH|PUT|DELETE) ' "$fx/$1/log"; then bad "$1" "a write was requested: $(cat "$fx/$1/log")"; fi
}
nodeskhud() { # nodeskhud <case>: nothing was requested under the other repo
    if grep -qF "$d" "$fx/$1/log"; then bad "$1" "a request went to the other repo: $(cat "$fx/$1/log")"; fi
}
nodotfiles() { # nodotfiles <case>: nothing was requested under this checkout's own repo
    if grep -qF "$o" "$fx/$1/log"; then bad "$1" "a request went to the current repo: $(cat "$fx/$1/log")"; fi
}
printf '## Description\n\nthe bug\n\n```md\n## Fenced\n```\n' >"$fx/issue-body.md"
printf '# Title only\n\n```md\n## Description\n```\n' >"$fx/issue-body-fenced.md"
printf 'no heading at all\n' >"$fx/issue-body-none.md"

mk issue-ok
ROUTES="$r_repo
$r_user
$r_prepo
$r_patch"
EXACT="$rq
GET user
POST $d/issues {\"assignees\":[\"cwchen-twn\"],\"body\":\"## Description\n\nthe bug\n\n\`\`\`md\n## Fenced\n\`\`\`\n\",\"title\":\"A bug\"}
PATCH $d/issues/23 {\"content_version\":0,\"projects\":[2]}"
t issue-ok 0 23 "$rq
GET user
POST $d/issues
PATCH $d/issues/23" -- issue cwchen-twn/catopia-deskhud --title "A bug" --body-file "$fx/issue-body.md"
nodotfiles issue-ok

mk issue-stdin
ROUTES="$r_repo
$r_user
$r_prepo
$r_patch"
STDIN=$fx/issue-body.md
t issue-stdin 0 23 "$rq
GET user
POST $d/issues
PATCH $d/issues/23" -- issue cwchen-twn/catopia-deskhud --title "A bug" --body-file -

# refused before any request: the title and the body
bad_in() { # bad_in <case> <message glob> <devflow args after `issue cwchen-twn/catopia-deskhud`>
    local n=$1 m=$2
    shift 2
    mk "$n"
    ROUTES=""
    t "$n" 2 "$m" "" -- issue cwchen-twn/catopia-deskhud "$@"
}
bad_in issue-empty-title "devflow: --title is empty or has a line break" --title " " --body-file "$fx/issue-body.md"
bad_in issue-newline-title "devflow: --title is empty or has a line break" --title $'a\nb' --body-file "$fx/issue-body.md"
bad_in issue-no-description "devflow: the body has no '## Description' heading*" --title T --body-file "$fx/issue-body-none.md"
bad_in issue-fenced-description "devflow: the body has no '## Description' heading*" --title T --body-file "$fx/issue-body-fenced.md"
bad_in issue-no-file "devflow: --body-file $fx/nope.md: *" --title T --body-file "$fx/nope.md"
bad_in issue-no-title "devflow issue: error: the following arguments are required: --title" --body-file "$fx/issue-body.md"

# a malformed or unknown owner/repo: exit 2, no request at all (or only the lookup), never a write
for spec in a a/b/c 'a;id/b' ../x 'cwchen-twn/..' https://host/a/b 'a b/c' '' 'cwchen-twn/x$(id)'; do
    k=$((${k:-0} + 1))
    n=issue-badrepo-$k
    mk "$n"
    ROUTES=""
    t "$n" 2 "devflow: '$spec' is not <owner>/<repo>*" "" -- issue "$spec" --title T --body-file "$fx/issue-body.md"
done

mk issue-unknown-owner
ROUTES=""
t issue-unknown-owner 2 "devflow: no board for owner stranger: add it to BOARDS in devflow" "" -- issue stranger/x --title T --body-file "$fx/issue-body.md"

mk issue-missing-repo
ROUTES="GET repos/cwchen-twn/nope 404 err-404.json"
t issue-missing-repo 2 "devflow: no repo cwchen-twn/nope on git.example.org" "GET repos/cwchen-twn/nope" -- issue cwchen-twn/nope --title T --body-file "$fx/issue-body.md"
nowrite issue-missing-repo

mk issue-wrong-host
ROUTES="GET $d 200 repo-catopia-deskhud.json"
t issue-wrong-host 2 "devflow: cwchen-twn/catopia-deskhud is on 'git.chenantunez.com', not on origin's host git.example.org*" "$rq" -- issue cwchen-twn/catopia-deskhud --title T --body-file "$fx/issue-body.md"
nowrite issue-wrong-host

mk issue-other-host
ROUTES="GET $d 200 repo-catopia-deskhud-other-host.json"
t issue-other-host 2 "devflow: cwchen-twn/catopia-deskhud is on 'git.other.example', not*" "$rq" -- issue cwchen-twn/catopia-deskhud --title T --body-file "$fx/issue-body.md"
nowrite issue-other-host

mk issue-archived
ROUTES="GET $d 200 repo-catopia-deskhud-archived.json"
t issue-archived 2 "devflow: cwchen-twn/catopia-deskhud is archived*" "$rq" -- issue cwchen-twn/catopia-deskhud --title T --body-file "$fx/issue-body.md"
nowrite issue-archived

mk issue-noissues
ROUTES="GET $d 200 repo-catopia-deskhud-noissues.json"
t issue-noissues 2 "devflow: cwchen-twn/catopia-deskhud has issues turned off" "$rq" -- issue cwchen-twn/catopia-deskhud --title T --body-file "$fx/issue-body.md"
nowrite issue-noissues

mk issue-wrongname
ROUTES="GET $d 200 repo-catopia-deskhud-wrongname.json"
t issue-wrongname 2 "devflow: asked for cwchen-twn/catopia-deskhud, the forge answered with 'cwchen-twn/other'" "$rq" -- issue cwchen-twn/catopia-deskhud --title T --body-file "$fx/issue-body.md"
nowrite issue-wrongname

# the POST went through: a bad answer or a failed board PATCH names the issue, and says it was created
mk issue-post-wrongrepo
ROUTES="$r_repo
$r_user
POST $d/issues 201 post-issue-deskhud-wrongrepo.json"
t issue-post-wrongrepo 1 "devflow: issue 23 was created, but the answer names the repo 'cwchen-twn/other', not cwchen-twn/catopia-deskhud*" "$rq
GET user
POST $d/issues" -- issue cwchen-twn/catopia-deskhud --title T --body-file "$fx/issue-body.md"

mk issue-post-nonumber
ROUTES="$r_repo
$r_user
POST $d/issues 201 post-issue-deskhud-nonumber.json"
t issue-post-nonumber 1 "devflow: an issue may be created in cwchen-twn/catopia-deskhud, but the answer has no number*" "$rq
GET user
POST $d/issues" -- issue cwchen-twn/catopia-deskhud --title T --body-file "$fx/issue-body.md"

mk issue-post-200
ROUTES="$r_repo
$r_user
POST $d/issues 200 post-issue-deskhud-201.json"
t issue-post-200 1 "devflow: POST $d/issues: HTTP 200: an issue may be created in cwchen-twn/catopia-deskhud, check the repo before a rerun" "$rq
GET user
POST $d/issues" -- issue cwchen-twn/catopia-deskhud --title T --body-file "$fx/issue-body.md"

mk issue-board-fails
ROUTES="$r_repo
$r_user
$r_prepo
PATCH $d/issues/23 404 err-404.json"
t issue-board-fails 1 "devflow: issue cwchen-twn/catopia-deskhud#23 was created WITHOUT the board (PATCH $d/issues/23: HTTP 404: not found): don't run \`devflow issue\` again*" "$rq
GET user
POST $d/issues
PATCH $d/issues/23" -- issue cwchen-twn/catopia-deskhud --title T --body-file "$fx/issue-body.md"

mk issue-board-missing
ROUTES="$r_repo
$r_user
$r_prepo
PATCH $d/issues/23 201 post-issue-deskhud-201.json"
t issue-board-missing 1 "devflow: issue cwchen-twn/catopia-deskhud#23 was created WITHOUT the board (the board PATCH answered without project 2): don't run \`devflow issue\` again*" "$rq
GET user
POST $d/issues
PATCH $d/issues/23" -- issue cwchen-twn/catopia-deskhud --title T --body-file "$fx/issue-body.md"

mk issue-post-noassignee
ROUTES="$r_repo
$r_user
POST $d/issues 201 post-issue-deskhud-noassignee.json
$r_patch"
t issue-post-noassignee 1 "devflow: issue cwchen-twn/catopia-deskhud#23 was created and boarded, but the answer does not list cwchen-twn as assignee: don't run \`devflow issue\` again" "$rq
GET user
POST $d/issues
PATCH $d/issues/23" -- issue cwchen-twn/catopia-deskhud --title T --body-file "$fx/issue-body.md"

mk issue-post-4xx
ROUTES="$r_repo
$r_user
POST $d/issues 404 err-404.json"
t issue-post-4xx 1 "devflow: POST $d/issues: HTTP 404: not found" "$rq
GET user
POST $d/issues" -- issue cwchen-twn/catopia-deskhud --title T --body-file "$fx/issue-body.md"

mk issue-post-tea-exit
ROUTES="$r_repo
$r_user"
t issue-post-tea-exit 1 "devflow: POST $d/issues: tea exited 99*an issue may be created in cwchen-twn/catopia-deskhud, check the repo before a rerun" "$rq
GET user
POST $d/issues" -- issue cwchen-twn/catopia-deskhud --title T --body-file "$fx/issue-body.md"

# after the POST, every failure of the board step names the issue and says not to rerun
mk issue-board-nover
ROUTES="$r_repo
$r_user
POST $d/issues 201 post-issue-deskhud-nover.json"
t issue-board-nover 1 "devflow: issue cwchen-twn/catopia-deskhud#23 was created WITHOUT the board (see the message above): don't run \`devflow issue\` again, add it by hand" "$rq
GET user
POST $d/issues" -- issue cwchen-twn/catopia-deskhud --title T --body-file "$fx/issue-body.md"
grep -qF "devflow: issues/23: the answer has no integer content_version" "$fx/issue-board-nover/out" || bad issue-board-nover "the first message is missing"

mk issue-board-empty
ROUTES="$r_repo
$r_user
$r_prepo
PATCH $d/issues/23 201 patch-issue-empty.txt"
t issue-board-empty 1 "devflow: issue cwchen-twn/catopia-deskhud#23 was created WITHOUT the board (the answer is malformed: *): don't run \`devflow issue\` again, add it by hand" "$rq
GET user
POST $d/issues
PATCH $d/issues/23" -- issue cwchen-twn/catopia-deskhud --title T --body-file "$fx/issue-body.md"

mk issue-board-list
ROUTES="$r_repo
$r_user
$r_prepo
PATCH $d/issues/23 201 patch-issue-list.json"
t issue-board-list 1 "devflow: issue cwchen-twn/catopia-deskhud#23 was created WITHOUT the board (the answer is malformed: *): don't run \`devflow issue\` again, add it by hand" "$rq
GET user
POST $d/issues
PATCH $d/issues/23" -- issue cwchen-twn/catopia-deskhud --title T --body-file "$fx/issue-body.md"

# --repo on body: the issue of the other repo, the comment check against its path; without it, this repo
mk body-repo
infile body-repo '## Design\n\nnew design\n'
EXACT="$rq
GET $d/issues/23
PATCH $d/issues/23 {\"body\":\"$b_head$b_new$b_ref\",\"content_version\":5}"
ROUTES="$r_repo
GET $d/issues/23 200 issue-deskhud-23-sections.json
PATCH $d/issues/23 201 patch-issue-sections-201.json"
t body-repo 0 7 "$rq
GET $d/issues/23
PATCH $d/issues/23" -- body issue 23 --repo cwchen-twn/catopia-deskhud --section '## Design' --from "$fx/body-repo/in.md"
nodotfiles body-repo

mk body-repo-equals
infile body-repo-equals '## Design\n\nnew design\n'
ROUTES="$r_repo
GET $d/issues/23 200 issue-deskhud-23-sections.json
PATCH $d/issues/23 201 patch-issue-sections-201.json"
t body-repo-equals 0 7 "$rq
GET $d/issues/23
PATCH $d/issues/23" -- body issue 23 --repo=cwchen-twn/catopia-deskhud --section '## Design' --from "$fx/body-repo-equals/in.md"
nodotfiles body-repo-equals

mk body-norepo
infile body-norepo '## Design\n\nnew design\n'
ROUTES="$r_isec
$r_ipatch"
t body-norepo 0 7 "$iq
$ip" -- body issue 388 --section '## Design' --from "$fx/body-norepo/in.md"
nodeskhud body-norepo

# a comment is checked against the target repo's path: a comment of this repo's issue 23 is refused
mk body-repo-comment
infile body-repo-comment '## Notes\n\nnew\n'
ROUTES="$r_repo
$r_user
GET $d/issues/comments/8174 200 comment-8174.json"
t body-repo-comment 1 "devflow: comment 8174 does not belong to issue 23" "$rq
GET user
GET $d/issues/comments/8174" -- body issue 23 --repo cwchen-twn/catopia-deskhud --comment 8174 --section '## Notes' --from "$fx/body-repo-comment/in.md"
nowrite body-repo-comment

mk body-repo-bad
infile body-repo-bad '## Design\n\nnew design\n'
ROUTES=""
t body-repo-bad 2 "devflow: 'a;id/b' is not <owner>/<repo>*" "" -- body issue 23 --repo 'a;id/b' --section '## Design' --from "$fx/body-repo-bad/in.md"
mk body-repo-novalue
ROUTES=""
t body-repo-novalue 2 "devflow body: error: argument --repo: expected one argument" "" -- body issue 23 --section '## Design' --from x --repo
mk body-repo-missing
infile body-repo-missing '## Design\n\nnew design\n'
ROUTES="GET repos/cwchen-twn/nope 404 err-404.json"
t body-repo-missing 2 "devflow: no repo cwchen-twn/nope on git.example.org" "GET repos/cwchen-twn/nope" -- body issue 23 --repo cwchen-twn/nope --section '## Design' --from "$fx/body-repo-missing/in.md"
nowrite body-repo-missing
mk body-repo-wrong-host
infile body-repo-wrong-host '## Design\n\nnew design\n'
ROUTES="GET $d 200 repo-catopia-deskhud.json"
t body-repo-wrong-host 2 "devflow: cwchen-twn/catopia-deskhud is on 'git.chenantunez.com'*" "$rq" -- body issue 23 --repo cwchen-twn/catopia-deskhud --section '## Design' --from "$fx/body-repo-wrong-host/in.md"
nowrite body-repo-wrong-host

# --repo on status: the other repo's issue gets the status comment
mk status-repo
ROUTES="$r_repo
$r_user
GET $d/issues/23/comments 200 comments-empty.json
GET $d/issues/23 200 issue-deskhud-23-sections.json
POST $d/issues/23/comments 201 post-comment-201.json"
t status-repo 0 "$url201" "$rq
GET user
GET $d/issues/23/comments
GET $d/issues/23
POST $d/issues/23/comments" -- status 23 --repo cwchen-twn/catopia-deskhud started
nodotfiles status-repo

mk status-repo-bad
ROUTES="GET $d 200 repo-catopia-deskhud-archived.json"
t status-repo-bad 2 "devflow: cwchen-twn/catopia-deskhud is archived*" "$rq" -- status 23 --repo=cwchen-twn/catopia-deskhud started
nowrite status-repo-bad

mk lessons-repo
ROUTES="$r_repo
GET $d/pulls/390 200 pull-lessons-none.json"
t lessons-repo 0 '[]' "$rq
GET $d/pulls/390" -- lessons 390 --repo cwchen-twn/catopia-deskhud
nodotfiles lessons-repo

# ---- prs: the repo's PRs by state, read-only (#435) ----
t433=$(printf '#433\tmerged\t431-mermaid-zoom-cache\tperf(nvim): <leader>mz opens an unchanged mermaid diagram at once from a cache')
t432=$(printf '#432\tmerged\t427-devflow-other-repos\tfeat(devflow): devflow opens issues in other repos, and body, status and lessons take --repo')
t335=$(printf '#335\tclosed unmerged\t325-guard-worktree-to-be\tWIP: fix(claude): The main-worktree guard lets a command write into the worktree it creates')
t390=$(printf '#390\topen\t390-harness-log\tWIP: feat(claude): The harness logs its own use to a local JSONL file through documented hook events')
pq() { echo "GET $o/pulls?state=$1&limit=50&page=$2"; }
pr() { echo "GET $o/pulls?state=$1&limit=50&page=$2 200 $3"; }
allget() { # allget <case>: every request logged is a GET
    if grep -qvE '^GET ' "$fx/$1/log"; then bad "$1" "a request that is not a GET: $(cat "$fx/$1/log")"; fi
}
outis() { # outis <case> <expected output>
    [ "$(cat "$fx/$1/out")" = "$2" ] || bad "$1" "the output is not the expected one:
$(cat "$fx/$1/out")
expected:
$2"
}

# the default is all: the server is asked for all, the lines come in the server's order
mk prs-all
ROUTES="$(pr all 1 pulls-list-states.json)
$(pr all 2 pulls-empty.json)"
t prs-all 0 "$t335" "$(pq all 1)
$(pq all 2)" -- prs
outis prs-all "$t390
$t433
$t335"
allget prs-all

# open: the server filters open, the rest is kept
mk prs-open
ROUTES="$(pr open 1 pulls-list-states.json)
$(pr open 2 pulls-empty.json)"
t prs-open 0 "$t390" "$(pq open 1)
$(pq open 2)" -- prs --state open
outis prs-open "$t390"
allget prs-open

# merged, unmerged and closed all ask the server for closed and split the answer here
mk prs-merged
ROUTES="$(pr closed 1 pulls-list.json)
$(pr closed 2 pulls-empty.json)"
t prs-merged 0 "$t432" "$(pq closed 1)
$(pq closed 2)" -- prs --state merged
outis prs-merged "$t433
$t432"
allget prs-merged

mk prs-unmerged
ROUTES="$(pr closed 1 pulls-list.json)
$(pr closed 2 pulls-empty.json)"
t prs-unmerged 0 "$t335" "$(pq closed 1)
$(pq closed 2)" -- prs --state unmerged
outis prs-unmerged "$t335"
allget prs-unmerged

mk prs-closed
ROUTES="$(pr closed 1 pulls-list.json)
$(pr closed 2 pulls-empty.json)"
t prs-closed 0 "$t335" "$(pq closed 1)
$(pq closed 2)" -- prs --state closed
outis prs-closed "$t433
$t432
$t335"
allget prs-closed

# several pages: read until an empty page, the lines in page order
mk prs-pages
ROUTES="$(pr all 1 pulls-prs-p1.json)
$(pr all 2 pulls-prs-p2.json)
$(pr all 3 pulls-empty.json)"
t prs-pages 0 "$t335" "$(pq all 1)
$(pq all 2)
$(pq all 3)" -- prs
outis prs-pages "$t390
$t433
$t432
$t335"
allget prs-pages

# a title's control characters (ESC, BEL, a tab) print as spaces: the answer is the real capture with #390's title
# given an OSC sequence, written in the case's directory (fake-tea reads an absolute fixture path as is)
mk prs-ctrl
python3 -I - "$fxdir/pulls-list-states.json" "$fx/prs-ctrl/pulls-ctrl.json" <<'EOF'
import json, sys
prs = json.load(open(sys.argv[1]))
for pr in prs:
    if pr["number"] == 390:
        pr["title"] = "a\x1b]0;x\x07b\tc"
json.dump(prs, open(sys.argv[2], "w"))
EOF
ROUTES="$(pr open 1 "$fx/prs-ctrl/pulls-ctrl.json")
$(pr open 2 pulls-empty.json)"
t prs-ctrl 0 "#390*" "$(pq open 1)
$(pq open 2)" -- prs --state open
outis prs-ctrl "$(printf '#390\topen\t390-harness-log\ta ]0;x b c')"

# a reader that closes the pipe early (`| head -1`) ends it quietly: exit 0, nothing on stderr. The reader here is
# `true`, which closes the pipe before devflow's first line (it runs fake-tea first), so the write always fails
mk prs-pipe
printf '%s\n' "$(pr all 1 pulls-prs-p1.json)" "$(pr all 2 pulls-empty.json)" >"$fx/prs-pipe/routes"
# set +e: under -e and pipefail a failing devflow would end the subshell before its status is written
(
    set +e
    cd "$repo" && env PATH="$fx/bin:$PATH" FAKE_TEA_ROUTES="$fx/prs-pipe/routes" FAKE_TEA_LOG="$fx/prs-pipe/log" \
        python3 -I "$script" prs 2>"$fx/prs-pipe/err" | true
    echo "${PIPESTATUS[0]}" >"$fx/prs-pipe/rc"
)
if [ "$(cat "$fx/prs-pipe/rc")" != 0 ] || [ -s "$fx/prs-pipe/err" ]; then
    bad prs-pipe "exit $(cat "$fx/prs-pipe/rc"), stderr: $(cat "$fx/prs-pipe/err")"
else
    echo "ok   prs-pipe"
fi

# --limit stops printing and paging at N: the second page is never asked for
mk prs-limit
ROUTES="$(pr all 1 pulls-prs-p1.json)"
t prs-limit 0 "$t433" "$(pq all 1)" -- prs --limit 2
outis prs-limit "$t390
$t433"
allget prs-limit

# a limit that the first page can't fill goes on to the next page and stops there
mk prs-limit-page2
ROUTES="$(pr all 1 pulls-prs-p1.json)
$(pr all 2 pulls-prs-p2.json)"
t prs-limit-page2 0 "$t432" "$(pq all 1)
$(pq all 2)" -- prs --limit 3
outis prs-limit-page2 "$t390
$t433
$t432"
allget prs-limit-page2

# the limit counts the lines kept, not the PRs read
mk prs-limit-filter
ROUTES="$(pr closed 1 pulls-list.json)"
t prs-limit-filter 0 "$t335" "$(pq closed 1)" -- prs --state unmerged --limit 1
outis prs-limit-filter "$t335"

# an empty repo: a note on stderr, exit 0
mk prs-empty
ROUTES="$(pr all 1 pulls-empty.json)"
t prs-empty 0 "devflow: no all pull requests" "$(pq all 1)" -- prs
allget prs-empty

# --repo: the other repo's list, after the repo lookup, even with issues off
mk prs-repo
ROUTES="$r_repo
GET $d/pulls?state=all&limit=50&page=1 200 pulls-list.json
GET $d/pulls?state=all&limit=50&page=2 200 pulls-empty.json"
t prs-repo 0 "$t335" "$rq
GET $d/pulls?state=all&limit=50&page=1
GET $d/pulls?state=all&limit=50&page=2" -- prs --repo cwchen-twn/catopia-deskhud
outis prs-repo "$t433
$t432
$t335"
nodotfiles prs-repo
allget prs-repo
mk prs-repo-noissues
ROUTES="GET $d 200 repo-catopia-deskhud-noissues.json
GET $d/pulls?state=all&limit=50&page=1 200 pulls-empty.json"
t prs-repo-noissues 0 "devflow: no all pull requests" "$rq
GET $d/pulls?state=all&limit=50&page=1" -- prs --repo cwchen-twn/catopia-deskhud
mk prs-repo-bad
ROUTES=""
t prs-repo-bad 2 "devflow: 'a;id/b' is not <owner>/<repo>*" "" -- prs --repo 'a;id/b'
mk prs-repo-archived
ROUTES="GET $d 200 repo-catopia-deskhud-archived.json"
t prs-repo-archived 2 "devflow: cwchen-twn/catopia-deskhud is archived*" "$rq" -- prs --repo cwchen-twn/catopia-deskhud
nowrite prs-repo-archived

# a bad argument exits 2 before any request
mk prs-bad-state
ROUTES=""
t prs-bad-state 2 "devflow prs: error: argument --state: invalid choice: 'nope'*" "" -- prs --state nope
mk prs-limit-zero
ROUTES=""
t prs-limit-zero 2 "devflow prs: error: argument --limit: '0' is not a whole number of 1 or more" "" -- prs --limit 0
mk prs-limit-word
ROUTES=""
t prs-limit-word 2 "devflow prs: error: argument --limit: 'many' is not a whole number of 1 or more" "" -- prs --limit many
mk prs-limit-negative
ROUTES=""
t prs-limit-negative 2 "devflow prs: error: argument --limit: '-1' is not a whole number of 1 or more" "" -- prs --limit=-1

exit "$fail"
