#!/usr/bin/env bash
# devflow clean --prune: every finished issue branch at once. Part of `make test/devflow`.
#   scripts/check-devflow-prune.sh [path to devflow]
# shellcheck disable=SC2016,SC2053 # the fragments hold literal backticks and $, and the expected last line is a glob
set -euo pipefail

# shellcheck source=scripts/devflow-tea-lib.sh
. "$(dirname "$0")/devflow-tea-lib.sh"

# ---- clean --prune: every finished issue branch at once (#454) ----
line() { # line <case> <exact output line>
    grep -qxF -- "$2" "$fx/$1/out" || bad "$1" "the output lacks the line: $2"
}
has() { grep -qF -- "$2" "$fx/$1/out" || bad "$1" "the output lacks: $2"; }
getonly() { ! grep -v '^GET ' "$fx/$1/log" | grep -q . || bad "$1" "a request other than a GET was sent"; }
wtp() { printf '%s' "$repo/.claude/worktrees/$1"; }
q_pages="$q_plist
$q_p2"
states="$r_plist pulls-list-states.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json"
r_i388="GET $o/issues/388 200 issue-388-closed.json"
r_i408="GET $o/issues/408 200 issue-408.json"
r_i999="GET $o/issues/999 404 err-404.json"
c388="GET $o/issues/388/comments 200 comments-empty.json
POST $o/issues/388/comments 201 post-comment-201.json"
# prsha <fixture>: a copy of a captured PR list in the case's dir, each head.sha set to the local branch's tip (a PR's
# head.sha stays the branch's own tip through a server rebase); prints its path
prsha() {
    python3 -I - "$fxdir/$1" "$fx/$cur/$1" "$repo" <<'EOF'
import json, subprocess, sys

src, out, repo = sys.argv[1:]
prs = json.load(open(src))
for pr in prs:
    ref = "refs/heads/" + pr["head"]["label"]
    p = subprocess.run(["git", "-C", repo, "rev-parse", "--verify", "-q", ref], capture_output=True, text=True)
    if not p.returncode:
        pr["head"]["sha"] = p.stdout.strip()
json.dump(prs, open(out, "w"))
EOF
    printf '%s' "$fx/$cur/$1"
}
# jsonset <fixture> <python statement on d>: an edited copy of a fixture in the case's dir; prints its path
jsonset() {
    local out
    out=$(mktemp "$fx/$cur/json.XXXXXX")
    python3 -I -c 'import json, sys; d = json.load(open(sys.argv[1])); exec(sys.argv[3]); json.dump(d, open(sys.argv[2], "w"))' \
        "$fxdir/$1" "$out" "$2"
    printf '%s' "$out"
}
use_states() { # the open, merged and closed list, at the case's branch tips
    states="$r_plist $(prsha pulls-list-states.json)
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json"
}
use_390() { # the merged PR of 390, at the case's branch tip
    r_390="$r_plist $(prsha pulls-list-390.json)
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json"
}
mk_prune() { # mk_prune <case>: merged, closed unmerged, open, and no-PR branches with a closed, an open and no issue
    mk "$1"
    mkbranch 431-mermaid-zoom-cache
    server_merge ff 431-mermaid-zoom-cache
    mkbranch $cb
    pushed $cb
    mkbranch 390-harness-log
    git -C "$repo" branch --no-track 388-paved-road origin/main
    git -C "$repo" branch --no-track 408-still-open origin/main
    git -C "$repo" branch --no-track 999-no-issue origin/main
    use_states
}
exists() { git -C "$repo" rev-parse --verify -q "refs/heads/$2" >/dev/null || bad "$1" "the branch $2 was removed"; }
absent() { ! git -C "$repo" rev-parse --verify -q "refs/heads/$2" >/dev/null || bad "$1" "the branch $2 is still there"; }

mk_prune prune-preview
ROUTES="$states
$r_i388
$r_i408
$r_i999"
t prune-preview 0 "1 to remove, 5 kept; to remove: devflow clean --prune --yes" "$q_pages
GET $o/issues/388
GET $o/issues/408
GET $o/issues/999" -- clean --prune
getonly prune-preview
line prune-preview "keep  $cb  $(wtp $cb)  PR #335 closed unmerged  PR closed unmerged: needs --abandoned"
line prune-preview "keep  388-paved-road  -  no PR  no PR, issue closed: needs --abandoned"
line prune-preview "keep  390-harness-log  $(wtp 390-harness-log)  PR #390 open  open PR"
line prune-preview "keep  408-still-open  -  no PR  no PR, and its issue is open"
line prune-preview "would remove  431-mermaid-zoom-cache  $(wtp 431-mermaid-zoom-cache)  PR #433 merged  merged"
line prune-preview "keep  999-no-issue  -  no PR  no PR, and its issue can't be read as an issue"
for b in 431-mermaid-zoom-cache $cb 390-harness-log; do kept prune-preview "$b"; done
for b in 388-paved-road 408-still-open 999-no-issue; do exists prune-preview "$b"; done

mk_prune prune-yes
ROUTES="$states
$r_i388
$r_i408
$r_i999"
t prune-yes 0 "1 removed, 5 kept" "$q_pages
GET $o/issues/388
GET $o/issues/408
GET $o/issues/999" -- clean --prune --yes
getonly prune-yes
gone prune-yes 431-mermaid-zoom-cache
for b in $cb 390-harness-log; do kept prune-yes "$b"; done
for b in 388-paved-road 408-still-open 999-no-issue; do exists prune-yes "$b"; done

mk_prune prune-abandoned-preview
ROUTES="$states
$r_i388
$r_i408
$r_i999"
t prune-abandoned-preview 0 "3 to remove, 3 kept; to remove: devflow clean --prune --abandoned --yes" "$q_pages
GET $o/issues/388
GET $o/issues/408
GET $o/issues/999" -- clean --prune --abandoned
getonly prune-abandoned-preview
line prune-abandoned-preview "would remove  $cb  $(wtp $cb)  PR #335 closed unmerged  PR closed unmerged"
line prune-abandoned-preview "would remove  388-paved-road  -  no PR  no PR, issue closed"
kept prune-abandoned-preview $cb
exists prune-abandoned-preview 388-paved-road

# --abandoned --yes: each abandoned branch gets its status line after the removal, a merged one none
mk_prune prune-abandoned-yes
ROUTES="$states
$r_i388
$r_i408
$r_i999
$c325_comment
$c388"
LOGHAS=('cleaned up: PR #335 closed unmerged' 'cleaned up: no PR')
t prune-abandoned-yes 0 "3 removed, 3 kept" "$q_pages
$q_c325
GET $o/issues/388
GET user
GET $o/issues/388/comments
GET $o/issues/388
POST $o/issues/388/comments
GET $o/issues/408
GET $o/issues/999" -- clean --prune --abandoned --yes
gone prune-abandoned-yes $cb
gone prune-abandoned-yes 431-mermaid-zoom-cache
absent prune-abandoned-yes 388-paved-road
kept prune-abandoned-yes 390-harness-log
exists prune-abandoned-yes 408-still-open
exists prune-abandoned-yes 999-no-issue

# merged branches that would lose work, or are in use, are kept: one case each, with --yes
q_keep="$q_pages"
keepcase() { # keepcase <case> <reason glob fragment>: run --prune --yes on the prepared case, which keeps 390
    ROUTES="$r_390"
    t "$1" 0 "0 removed, 1 kept" "$q_keep" -- clean --prune --yes
    has "$1" "$2"
}
mk390() { # mk390 <case>: a merged 390 branch with its worktree
    mk "$1"
    mkbranch 390-harness-log
    server_merge ff 390-harness-log
    use_390
}
mk390 prune-dirty
echo x >"$(wtp 390-harness-log)/notes.txt"
keepcase prune-dirty "would lose work: uncommitted or untracked: ?? notes.txt"
merged_kept prune-dirty
mk390 prune-uncommitted
echo more >>"$(wtp 390-harness-log)/change.txt"
keepcase prune-uncommitted "would lose work: uncommitted or untracked:  M change.txt"
merged_kept prune-uncommitted
mk390 prune-ignored
printf '.env\n' >"$repo/.git/info/exclude"
echo x >"$(wtp 390-harness-log)/.env"
keepcase prune-ignored "would lose work: ignored: .env"
merged_kept prune-ignored
mk390 prune-after-merge
echo later >"$(wtp 390-harness-log)/later.txt"
git -C "$(wtp 390-harness-log)" add later.txt
git -C "$(wtp 390-harness-log)" commit -q -m "feat(x): added after the merge"
ROUTES="$r_390
GET $o/issues/390 200 $(jsonset issue-390-merge-agent.json 'd["state"] = "closed"')"
t prune-after-merge 0 "0 removed, 1 kept" "$q_pages
GET $o/issues/390" -- clean --prune --yes
has prune-after-merge "would lose work: commit not on origin/main: "
has prune-after-merge "added after the merge"
merged_kept prune-after-merge
# git cherry skips merge commits, so one that is not on the target is looked for by itself
mk390 prune-merge-commit
git clone -q "$cbare" "$fx/$cur/other"
echo z >"$fx/$cur/other/z.txt"
git -C "$fx/$cur/other" add z.txt
git -C "$fx/$cur/other" commit -q -m "other: later on main"
git -C "$fx/$cur/other" push -q origin main
git -C "$repo" fetch -q origin
git -C "$(wtp 390-harness-log)" merge -q --no-ff --no-commit origin/main >/dev/null 2>&1
echo resolved >"$(wtp 390-harness-log)/only-in-the-merge.txt"
git -C "$(wtp 390-harness-log)" add only-in-the-merge.txt
git -C "$(wtp 390-harness-log)" commit -q -m "merge main with a change of its own"
ROUTES="$r_390
GET $o/issues/390 200 $(jsonset issue-390-merge-agent.json 'd["state"] = "closed"')"
t prune-merge-commit 0 "0 removed, 1 kept" "$q_pages
GET $o/issues/390" -- clean --prune --yes
has prune-merge-commit "would lose work: merge commit not on the target: "
merged_kept prune-merge-commit
mk prune-maincheckout
git -C "$repo" checkout -q -b 390-harness-log
use_390
keepcase prune-maincheckout "checked out in the main checkout"
exists prune-maincheckout 390-harness-log
mk390 prune-detached
git -C "$(wtp 390-harness-log)" checkout -q --detach
keepcase prune-detached "its worktree is on a detached HEAD"
merged_kept prune-detached
mk390 prune-locked
git -C "$repo" worktree lock --reason "in use" "$(wtp 390-harness-log)"
keepcase prune-locked "its worktree is locked"
merged_kept prune-locked
mk390 prune-locked-gone
git -C "$repo" worktree lock "$(wtp 390-harness-log)"
rm -rf "$(wtp 390-harness-log)"
keepcase prune-locked-gone "its worktree is locked"
exists prune-locked-gone 390-harness-log
mk390 prune-own-cwd
RUN_IN=$(wtp 390-harness-log)
keepcase prune-own-cwd "the command runs from its worktree"
merged_kept prune-own-cwd
mk390 prune-own-subdir
printf 'build/\n' >"$repo/.git/info/exclude"
mkdir -p "$(wtp 390-harness-log)/build/sub"
RUN_IN=$(wtp 390-harness-log)/build/sub
keepcase prune-own-subdir "the command runs from its worktree"
merged_kept prune-own-subdir
# a worktree dir deleted by hand is no reason to keep the branch
mk390 prune-gone-worktree
rm -rf "$(wtp 390-harness-log)"
ROUTES="$r_390"
t prune-gone-worktree 0 "1 removed, 0 kept" "$q_keep" -- clean --prune --yes
gone prune-gone-worktree 390-harness-log

# abandoned branches: a commit that is not on the remote branch keeps them, and with --remote one not on the target
mk prune-abandoned-unpushed
mkbranch $cb
use_states
ROUTES="$states"
t prune-abandoned-unpushed 0 "0 removed, 1 kept" "$q_pages" -- clean --prune --abandoned --yes
has prune-abandoned-unpushed "would lose work: commit not on origin/$cb nor origin/main: "
kept prune-abandoned-unpushed $cb
mk prune-remote-unmerged
mkbranch $cb
pushed $cb
use_states
ROUTES="$states"
t prune-remote-unmerged 0 "0 removed, 1 kept" "$q_pages" -- clean --prune --abandoned --remote --yes
has prune-remote-unmerged "would lose work: commit not on origin/main: "
kept prune-remote-unmerged $cb
git -C "$cbare" rev-parse --verify -q "refs/heads/$cb" >/dev/null || bad prune-remote-unmerged "the remote branch was deleted"

# --remote deletes origin/<branch> too, merged and abandoned
mk prune-remote
mkbranch 431-mermaid-zoom-cache
pushed 431-mermaid-zoom-cache
server_merge ff 431-mermaid-zoom-cache
mkbranch $cb
pushed $cb
server_merge ff $cb
use_states
ROUTES="$states
$c325_comment"
LOGHAS=('cleaned up: PR #335 closed unmerged, remote branch deleted')
t prune-remote 0 "2 removed, 0 kept" "$q_pages
$q_c325" -- clean --prune --abandoned --remote --yes
gone prune-remote $cb
gone prune-remote 431-mermaid-zoom-cache
for b in $cb 431-mermaid-zoom-cache; do
    ! git -C "$cbare" rev-parse --verify -q "refs/heads/$b" >/dev/null || bad prune-remote "origin still has $b"
done

# a failed removal and a failed check don't stop the other branches, and exit 1
mk_prune prune-failures
: >"$repo/.git/refs/heads/$cb.lock"
ROUTES="$states
GET $o/issues/388 500 err-500-merge.json
$r_i408
$r_i999"
t prune-failures 1 "1 removed, 3 kept, 2 failed" "$q_pages
GET $o/issues/388
GET $o/issues/408
GET $o/issues/999" -- clean --prune --abandoned --yes
has prune-failures "failed  $cb  $(wtp $cb)  PR #335 closed unmerged  see the error above; its worktree is gone"
has prune-failures "failed  388-paved-road  -  no PR  see the error above"
exists prune-failures $cb
exists prune-failures 388-paved-road
gone prune-failures 431-mermaid-zoom-cache
# only the status write fails: the branch is gone and the output says so
mk prune-nostatus
mkbranch $cb
pushed $cb
use_states
ROUTES="$states
GET user 200 user.json
GET $o/issues/325/comments 200 comments-flow.json
PATCH $o/issues/comments/8069 500 err-500-merge.json"
t prune-nostatus 1 "1 removed, 0 kept, 1 failed" "$q_pages
$q_c325" -- clean --prune --abandoned --yes
has prune-nostatus "removed  $cb  $(wtp $cb)  PR #335 closed unmerged  PR closed unmerged; the status line was NOT written"
gone prune-nostatus $cb

# a name used again: the old PR's head is not this branch's tip, so it decides nothing while the issue is open
r_i390="GET $o/issues/390 200 issue-390-merge-agent.json"
q_i390="$q_pages
GET $o/issues/390"
reused() { # reused <case>: a fresh `devflow start` worktree of 390, no commit yet
    mk "$1"
    mkbranch 390-harness-log 0
}
reused prune-reused
ROUTES="$r_plist pulls-list-390.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json
$r_i390"
t prune-reused 0 "0 removed, 1 kept" "$q_i390" -- clean --prune --yes
has prune-reused "its issue is open and the branch is not the head of PR #390"
merged_kept prune-reused
for case in "prune-reused-nohead:del d[0]['head']['sha']" "prune-reused-badhead:d[0]['head']['sha'] = 'main'"; do
    reused "${case%%:*}"
    ROUTES="$r_plist $(jsonset pulls-list-390.json "${case#*:}")
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json
$r_i390"
    t "${case%%:*}" 0 "0 removed, 1 kept" "$q_i390" -- clean --prune --yes
    merged_kept "${case%%:*}"
done
reused prune-reused-noissue
ROUTES="$r_plist pulls-list-390.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json
GET $o/issues/390 404 err-404.json"
t prune-reused-noissue 0 "0 removed, 1 kept" "$q_i390" -- clean --prune --yes
has prune-reused-noissue "its issue can't be read as an issue and the branch is not the head of PR #390"
merged_kept prune-reused-noissue
reused prune-reused-closed
ROUTES="$r_plist pulls-list-390.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json
GET $o/issues/390 200 $(jsonset issue-390-merge-agent.json 'd["state"] = "closed"')"
t prune-reused-closed 0 "1 removed, 0 kept" "$q_i390" -- clean --prune --yes
gone prune-reused-closed 390-harness-log
mk prune-reused-abandoned
mkbranch $cb 0
ROUTES="$r_plist pulls-list.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json
GET $o/issues/325 200 $(jsonset issue-388.json 'd["number"] = 325')"
t prune-reused-abandoned 0 "0 removed, 1 kept" "$q_pages
GET $o/issues/325" -- clean --prune --abandoned --yes
has prune-reused-abandoned "its issue is open and the branch is not the head of PR #335"
kept prune-reused-abandoned $cb
# merged by a server rebase: head.sha is still the branch's tip, so no issue is read
mk prune-rebased
mkbranch 390-harness-log
server_merge rebase 390-harness-log
use_390
ROUTES="$r_390"
t prune-rebased 0 "1 removed, 0 kept" "$q_pages" -- clean --prune --yes
gone prune-rebased 390-harness-log

# a tag with the branch's name: the short name would resolve to the tag, and the branch's commit would go unchecked
tagged() { git -C "$repo" tag "$1" origin/main; } # tagged <branch>
mk prune-tag
mkbranch 390-harness-log
tagged 390-harness-log
use_390
ROUTES="$r_390"
t prune-tag 0 "0 removed, 1 kept" "$q_pages" -- clean --prune --yes
has prune-tag "would lose work: commit not on origin/main: "
merged_kept prune-tag
mk prune-tag-noworktree
mkbranch 390-harness-log
git -C "$repo" worktree remove "$(wtp 390-harness-log)"
tagged 390-harness-log
use_390
ROUTES="$r_390"
t prune-tag-noworktree 0 "0 removed, 1 kept" "$q_pages" -- clean --prune --yes
exists prune-tag-noworktree 390-harness-log
mk clean-tag
mkbranch $cb
tagged $cb
ROUTES="$r_plist pulls-list.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json
$c325_comment"
t clean-tag 1 "devflow: nothing was removed; \`--discard\` removes it anyway (agents: ask the user first)" "$q_pages" -- clean 325
kept clean-tag $cb
mk clean-merged-tag
mkbranch 390-harness-log
server_merge ff 390-harness-log
echo later >"$(wtp 390-harness-log)/later.txt"
git -C "$(wtp 390-harness-log)" add later.txt
git -C "$(wtp 390-harness-log)" commit -q -m "feat(x): added after the merge"
tagged 390-harness-log
ROUTES="$r_plist pulls-list-390.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json
$r_status_comment"
t clean-merged-tag 1 "devflow: merged as $H, but git cherry shows 1 patch(es) of 390-harness-log*nothing was removed" "$q_pages
$q_status_comment" -- clean 390
merged_kept clean-merged-tag

# removing one branch unregisters no other missing worktree (moved, or on a disk that isn't mounted)
away() { # away: a second worktree of the case's clone whose directory is elsewhere now
    git -C "$repo" worktree add -q --no-track -b keep-me "$fx/$cur/away" origin/main
    mv "$fx/$cur/away" "$fx/$cur/moved"
}
registered() { git -C "$repo" worktree list --porcelain | grep -qxF "worktree $fx/$1/away" || bad "$1" "the other worktree was unregistered"; }
mk390 prune-gone-others
away
rm -rf "$(wtp 390-harness-log)"
ROUTES="$r_390"
t prune-gone-others 0 "1 removed, 0 kept" "$q_pages" -- clean --prune --yes
gone prune-gone-others 390-harness-log
registered prune-gone-others
mk clean-gone-others
mkbranch $cb
pushed $cb
away
rm -rf "$(wtp $cb)"
ROUTES="$r_plist pulls-list.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json
$c325_comment"
t clean-gone-others 0 "devflow: cleaned up: PR #335 closed unmerged" "$q_pages
$q_c325" -- clean 325
gone clean-gone-others $cb
registered clean-gone-others
mk clean-merged-nowt-others
mkbranch 390-harness-log
server_merge ff 390-harness-log
git -C "$repo" worktree remove "$(wtp 390-harness-log)"
away
ROUTES="$r_plist pulls-list-390.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json
$r_status_comment"
t clean-merged-nowt-others 0 "$merged_sha" "$q_pages
$q_status_comment" -- clean 390
gone clean-merged-nowt-others 390-harness-log
registered clean-merged-nowt-others

# origin/<branch> moves between the check and the delete: the lease refuses, and the new commit stays
raceshim() { # raceshim <branch>: a git that moves origin's branch just before a push, as another session would
    local real
    real=$(command -v git)
    mkdir -p "$fx/$cur/bin"
    cat >"$fx/$cur/bin/git" <<EOF
#!/bin/sh
if [ "\$1" = push ]; then
    c=\$($real -C "$cbare" commit-tree -p "$1" -m moved "$1^{tree}") && $real -C "$cbare" update-ref "refs/heads/$1" "\$c"
fi
exec $real "\$@"
EOF
    chmod +x "$fx/$cur/bin/git"
    EXTRA_ENV=("PATH=$fx/$cur/bin:$fx/bin:$PATH")
}
moved_kept() { # moved_kept <case> <branch>: origin still has the branch, with the other session's commit
    [ "$(git -C "$cbare" log -1 --format=%s "refs/heads/$2" 2>/dev/null)" = moved ] || bad "$1" "origin's new commit was deleted"
}
mk prune-remote-race
mkbranch 431-mermaid-zoom-cache
pushed 431-mermaid-zoom-cache
server_merge ff 431-mermaid-zoom-cache
use_states
ROUTES="$states"
raceshim 431-mermaid-zoom-cache
t prune-remote-race 1 "1 removed, 0 kept, 1 failed" "$q_pages" -- clean --prune --remote --yes
has prune-remote-race "the remote branch was NOT deleted"
moved_kept prune-remote-race 431-mermaid-zoom-cache
mk clean-remote-race
mkbranch $cb
pushed $cb
server_merge ff $cb
ROUTES="$r_plist pulls-list.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json
$c325_comment"
raceshim $cb
t clean-remote-race 1 "*failed to push*" "$q_pages" -- clean 325 --remote
moved_kept clean-remote-race $cb
mk clean-merged-remote-race
mkbranch 390-harness-log
git -C "$(wtp 390-harness-log)" push -q origin 390-harness-log
server_merge ff 390-harness-log
ROUTES="$r_plist pulls-list-390.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json
$r_status_comment"
raceshim 390-harness-log
t clean-merged-remote-race 1 "*failed to push*" "$q_pages
$q_status_comment" -- clean 390 --remote
moved_kept clean-merged-remote-race 390-harness-log

# a file name that is not UTF-8 is listed, not a crash
mk390 prune-nonutf8
echo x >"$(wtp 390-harness-log)/$(printf 'bad\377.txt')"
ROUTES="$r_390"
t prune-nonutf8 0 "0 removed, 1 kept" "$q_pages" -- clean --prune --yes
has prune-nonutf8 "would lose work: uncommitted or untracked: ?? bad .txt"
merged_kept prune-nonutf8
mk clean-nonutf8
mkbranch $cb
pushed $cb
echo x >"$(wtp $cb)/$(printf 'bad\377.txt')"
ROUTES="$r_plist pulls-list.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json"
t clean-nonutf8 1 "devflow: nothing was removed; \`--discard\` removes it anyway (agents: ask the user first)" "$q_pages" -- clean 325
has clean-nonutf8 "uncommitted or untracked: ?? bad .txt"
kept clean-nonutf8 $cb

# an error nobody foresaw (here a PR whose base is no object) fails its branch, and the next one is still processed
mk_prune prune-unexpected
python3 -I -c 'import json, sys; d = json.load(open(sys.argv[1])); d[2]["base"] = "oops"; json.dump(d, open(sys.argv[1], "w"))' \
    "$fx/$cur/pulls-list-states.json"
ROUTES="$states
$r_i388
$r_i408
$r_i999"
t prune-unexpected 1 "2 to remove, 3 kept, 1 failed; to remove: devflow clean --prune --abandoned --yes" "$q_pages
GET $o/issues/388
GET $o/issues/408
GET $o/issues/999" -- clean --prune --abandoned
has prune-unexpected "devflow: $cb: AttributeError: "
has prune-unexpected "failed  $cb  "

mk prune-empty
ROUTES=""
t prune-empty 0 "0 to remove, 0 kept" "" -- clean --prune

# usage errors: exit 2 before any request
for case in "prune-issue:clean --prune 325" "prune-list:clean --prune --list" "prune-discard:clean --prune --discard"; do
    mk "${case%%:*}"
    ROUTES=""
    read -ra args <<<"${case#*:}"
    t "${case%%:*}" 2 "devflow: clean --prune takes no issue, --list or --discard" "" -- "${args[@]}"
done
for case in "prune-yes-alone:clean --yes 325" "prune-abandoned-alone:clean --abandoned" "prune-list-yes:clean --list --yes"; do
    mk "${case%%:*}"
    ROUTES=""
    read -ra args <<<"${case#*:}"
    t "${case%%:*}" 2 "devflow: --yes and --abandoned go with clean --prune" "" -- "${args[@]}"
done

exit "$fail"
