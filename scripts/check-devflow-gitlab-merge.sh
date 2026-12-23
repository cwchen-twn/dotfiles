#!/usr/bin/env bash
# devflow merge and merge-asked on a GitLab origin: which MRs they take, what CI and GitLab must say first, and the one
# server rebase when the target moved. Part of `make test/devflow-gitlab`.
#   scripts/check-devflow-gitlab-merge.sh [path to devflow]
# shellcheck disable=SC2016,SC2034 # the fragments hold literal backticks and $, and the harness reads the variables
set -euo pipefail

# shellcheck source=scripts/devflow-gitlab-lib.sh
. "$(dirname "$0")/devflow-gitlab-lib.sh"

# -- merge --
view="$P/merge_requests/1?include_diverged_commits_count=true&include_rebase_in_progress=true"
q_view="GET $view"
q_merge="PUT $P/merge_requests/1/merge"
q_rebase="PUT $P/merge_requests/1/rebase"
S0=$(sha_of "$G/mr-moved.json")
S1=$(sha_of "$G/mr-moved-ready.json")
agent='d["description"] = "Closes #2\n\nMerge: agent (agreed in plan)"'
vary issue-ask.json issue-get.json 'd["description"] = d["description"].replace("Merge: agent", "Merge: ask")'
vary mr-ok.json mr-ci-success.json "$agent"
vary mr-draft.json mr-ci-success.json "$agent; d['title'] = 'Draft: ' + d['title']; d['detailed_merge_status'] = 'draft_status'"
vary mr-checking.json mr-ci-success.json "$agent; d['detailed_merge_status'] = 'checking'"
vary mr-landed.json mr-ci-success.json "$agent; d['state'] = 'merged'; d['detailed_merge_status'] = 'not_open'"
vary mr-need-rebase.json mr-moved.json "$agent; d['detailed_merge_status'] = 'need_rebase'"
r_ok="$(mr_routes "$v/mr-ok.json")"
r_done="$(mr_routes "$v/mr-ok.json" "$v/mr-ok.json" "$v/mr-landed.json")" # read, CI, merged
r_ready="$q_view 200 $v/mr-ok.json"
r_merge="$q_merge 200 mr-moved-merge.json"
q_checked="$q_mr
$q_project
$q_issue
$q_mr" # the MR, the project, the plan's class, CI
q_after="$q_mr
$q_user
$q_notes
$q_put"   # merged, and the status line
views() { # views <fixture...>: the answers of the MR's GET with the merge flags, in order
    local f
    for f in "$@"; do echo "$q_view 200 $f"; done
}
merge_case() { # merge_case <case> <want status> <want last line> <routes> <requests> [devflow args]: a branch, and `merge 1`
    mk "$1"
    mkbranch 2-first-change
    [ "${landed:-}" = "" ] || server_merge "$landed" 2-first-change
    [ "${prof:-}" = "" ] || profile "$prof"
    ROUTES="$r_project
$r_issue
$r_user
$r_notes
$r_put
$4"
    EXTRA_ENV=("${fast[@]}")
    # shellcheck disable=SC2086 # the words of the command
    t "$1" "$2" "$3" "$5" -- ${6:-merge 1}
}

# ready, CI passed, the plan says agent: the very sha is merged, and the branch goes
landed=ff
LOGHAS=("$q_merge {\"sha\":\"$S0\",\"should_remove_source_branch\":true,\"squash\":false}" "PR #1 merged as \`$S0\`")
merge_case merge-ok 0 "$S0" "$r_done
$r_ready
$r_merge" "$q_checked
$q_view
$q_merge
$q_after"
gone merge-ok

# a draft: re-read, made ready, then waited on while GitLab checks it
LOGHAS=("PUT $P/merge_requests/1 {\"title\":\"feat: 2-first-change\"}")
merge_case merge-draft 0 "$S0" "$(mr_routes "$v/mr-draft.json" "$v/mr-draft.json" "$v/mr-draft.json" "$v/mr-landed.json")
PUT $P/merge_requests/1 200 $v/mr-ok.json
$(views "$v/mr-checking.json" "$v/mr-checking.json" "$v/mr-ok.json")
$r_merge" "$q_checked
$q_mr
PUT $P/merge_requests/1
$(times 3 "$q_view")
$q_merge
$q_after"
gone merge-draft

# right after a rebase the old need_rebase comes with a diverged count of 0: read again, not merged or rebased
merge_case merge-stale 0 "$S0" "$r_done
$(views mr-moved-stale.json "$v/mr-ok.json")
$r_merge" "$q_checked
$q_view
$q_view
$q_merge
$q_after"

# GitLab answers while it is still merging
vary mr-locked.json mr-ci-success.json 'd["state"] = "locked"'
merge_case merge-locked 0 "$S0" "$r_done
$(views "$v/mr-ok.json" "$v/mr-locked.json" "$v/mr-landed.json")
$q_merge 200 $v/mr-locked.json" "$q_checked
$q_view
$q_merge
$q_view
$q_view
$q_after"

# a rerun: only what follows the merge; the status line is there already, so the comment is only looked up
mr_line="PR #1 merged as \`$S0\`"
vary notes-merged.json notes-get.json "
for n in d:
    if n['body'].startswith('<!-- flow:status -->'):
        n['body'] += '\n- 2026-12-15: $mr_line'"
mk merge-rerun
mkbranch 2-first-change
server_merge ff 2-first-change
ROUTES="$(mr_routes "$v/mr-landed.json")
$r_user
GET $N 200 $v/notes-merged.json
$r_issue"
t merge-rerun 0 "$S0" "$q_mr
$q_user
$q_notes
$q_issue" -- merge 1
gone merge-rerun

# another patch landed: nothing is removed
landed=other
merge_case merge-cherry-plus 1 "devflow: merged as $S0, but git cherry shows 1 patch(es) of 2-first-change not on origin/main (+ *): nothing was removed" "$r_done
$r_ready
$r_merge" "$q_checked
$q_view
$q_merge
$q_after"
kept merge-cherry-plus

# -- merge: the class --
landed=
r_plain="$(mr_routes mr-ci-success.json)"
q_class="$q_mr
$q_project
GET $P/merge_requests/1/diffs?per_page=100&page=1"
r_diffs="GET $P/merge_requests/1/diffs?per_page=100&page=1 200"
noclass="devflow: PR 1 is in no class (planned, docs, deps-minor): run \`devflow merge-asked 1\` if the user agrees"
vary mr-diffs-code.json mr-diffs.json 'd[1]["old_path"] = "x.sh"'
vary mr-diffs-nopath.json mr-diffs.json 'd[1]["old_path"] = None'
vary mr-diffs-one.json mr-diffs.json 'del d[1]'
merge_case merge-no-class 1 "$noclass" "$r_plain
$r_diffs $v/mr-diffs-code.json" "$q_class"
kept merge-no-class
merge_case merge-files-short 1 "devflow: PR 1: 1 files listed, but the PR has 2 changed files" "$r_plain
$r_diffs $v/mr-diffs-one.json" "$q_class"
merge_case merge-files-nopath 1 "devflow: PR 1: a changed file has no path" "$r_plain
$r_diffs $v/mr-diffs-nopath.json" "$q_class"
for c in "many:'1000+'" 'null:None'; do
    vary "mr-files-${c%%:*}.json" mr-ci-success.json "d['changes_count'] = ${c#*:}"
    merge_case "merge-files-${c%%:*}" 1 "devflow: PR 1: its changes_count is ${c#*:}, so its file list can't be read as complete" "$(mr_routes "$v/mr-files-${c%%:*}.json")" "$q_mr
$q_project"
done
vary mr-ask.json mr-ci-success.json "$agent"
mk merge-plan-asks # the MR says agent, the plan of its issue doesn't
ROUTES="$r_project
GET $P/issues/2 200 $v/issue-ask.json
$(mr_routes "$v/mr-ask.json")
$r_diffs $v/mr-diffs-code.json"
t merge-plan-asks 1 "$noclass" "$q_mr
$q_project
$q_issue
GET $P/merge_requests/1/diffs?per_page=100&page=1" -- merge 1

landed=ff
vary mr-plain-landed.json mr-ci-success.json 'd["state"] = "merged"'
r_plain_done="$(mr_routes mr-ci-success.json mr-ci-success.json "$v/mr-plain-landed.json")
$(views mr-ci-success.json)
$r_merge"
q_rest="$q_mr
$q_view
$q_merge
$q_mr
$q_user
$q_notes
$q_issue
$q_put" # CI, the merge, and the status line, whose issue wasn't read yet
merge_case merge-docs 0 "$S0" "$r_plain_done
$r_diffs mr-diffs.json" "$q_class
$q_rest"
gone merge-docs
merge_case merge-asked 0 "$S0" "$r_plain_done" "$q_mr
$q_project
$q_rest" "merge-asked 1"
gone merge-asked
landed=

# -- merge: what devflow doesn't merge on GitLab, asked or not --
vary mr-fork.json mr-ci-success.json "$agent; d['source_project_id'] = 1099"
vary mr-release.json mr-ci-success.json 'd["source_branch"] = "release"'
vary project-merge.json project.json 'd["merge_method"] = "merge"'
vary project-semi.json project.json 'd["merge_method"] = "rebase_merge"'
vary project-nomethod.json project.json 'd.pop("merge_method", None)'
vary project-squash.json project.json 'd["squash_option"] = "always"'
refused() { # refused <case> <message> <requests> <routes>: by merge and by merge-asked
    local c
    for c in merge merge-asked; do
        mk "$1-$c"
        profile "${prof:-maintenance-branch: none}"
        ROUTES=$4
        t "$1-$c" 1 "$2" "$3" -- "$c" 1
    done
}
refused merge-fork "devflow: PR 1 comes from a fork: devflow doesn't merge it" "$q_mr" "$(mr_routes "$v/mr-fork.json")"
prof=$maint
refused merge-release "devflow: PR 1 comes straight from the maintenance branch release: open one from an <issue>-merge-back branch instead" "$q_mr" "$(mr_routes "$v/mr-release.json")"
prof=
for c in "merge:'merge'" "semi:'rebase_merge'" 'nomethod:None'; do
    refused "merge-method-${c%%:*}" "devflow: the project's merge method is ${c#*:}: devflow merges only on \`ff\` (fast-forward)" "$q_mr
$q_project" "$r_ok
GET $P 200 $v/project-${c%%:*}.json"
done
refused merge-squash "devflow: the project always squashes, *" "$q_mr
$q_project" "$r_ok
GET $P 200 $v/project-squash.json"
refused merge-archived "devflow: group/sub/project is archived*" "$q_mr
$q_project" "$r_ok
GET $P 200 $v/project-archived.json"
refused merge-default-unnamed "$unnamed develop*" "$q_mr
$q_project" "$r_ok
GET $P 200 $v/project-develop.json"

# -- merge: CI --
q_noci="$q_mr
$q_project
$q_issue"
merge_ci() { # merge_ci <case> <message> <reads of CI> <change to the pipeline...>: refused, and nothing written
    local name=$1 msg=$2 reads=$3 i=0 files=()
    shift 3
    for c in "$@"; do
        i=$((i + 1))
        vary "$name-$i.json" mr-ci-success.json "$agent; $c"
        files+=("$v/$name-$i.json")
    done
    merge_case "$name" 1 "$msg" "$(mr_routes "$v/mr-ok.json" "${files[@]}")" "$q_noci
$(times "$reads" "$q_mr")"
    kept "$name"
}
status() { echo "d['head_pipeline']['status'] = '$1'"; }
nopipe='d["head_pipeline"] = None'
merge_ci merge-ci-failed "devflow: PR 1: CI is failure on $S0" 1 "$(status failed)"
merge_ci merge-ci-running "devflow: PR 1: CI is pending on $S0" 1 "$(status running)"
merge_ci merge-ci-manual "devflow: PR 1: pipeline 1020 is blocked on a manual job*" 1 "$(status manual)"
merge_ci merge-ci-other "devflow: PR 1: CI is pending on $S0" 1 'd["head_pipeline"]["sha"] = "0" * 40'
merge_ci merge-ci-late "devflow: PR 1: CI is pending on $S0" 3 "$nopipe" "$nopipe" "$(status running)"
merge_ci merge-ci-head-moved "devflow: PR 1: its head is no longer $S0*" 1 'd["sha"] = "0" * 40'
landed=ff
vary mr-nopipe.json mr-ci-success.json "$agent; $nopipe"
vary mr-skipped.json mr-ci-success.json "$agent; $(status skipped)"
for c in nopipe:3 skipped:1; do # no CI for the head: a planned PR merges on the gate, and says so
    f=$v/mr-${c%:*}.json
    files=("$f")
    for ((i = 0; i < ${c#*:}; i++)); do files+=("$f"); done
    merge_case "merge-ci-${c%:*}" 0 "$S0" "$(mr_routes "${files[@]}" "$v/mr-landed.json")
$r_ready
$r_merge" "$q_noci
$(times "${c#*:}" "$q_mr")
$q_view
$q_merge
$q_after"
    says "merge-ci-${c%:*}" "devflow: no CI ran on $S0: merging on the pre-push gate alone"
done
landed=

# -- merge: what GitLab says of the MR --
for s in not_approved conflict discussions_not_resolved ci_must_pass draft_status; do
    vary "mr-$s.json" mr-ci-success.json "$agent; d['detailed_merge_status'] = '$s'"
    merge_case "merge-status-$s" 1 "devflow: PR 1 is not mergeable: GitLab says '$s'" "$r_ok
$(views "$v/mr-$s.json")" "$q_checked
$q_view"
    kept "merge-status-$s"
done
merge_case merge-never-settles 1 "devflow: PR 1: GitLab still says 'checking' after 8 reads: run it again later" "$r_ok
$(views "$v/mr-checking.json")" "$q_checked
$(times 8 "$q_view")"
vary mr-pushed.json mr-ci-success.json 'd["sha"] = "0" * 40'
merge_case merge-head-moved 1 "devflow: PR 1: the head moved to 0* while merging; CI passed on $S0" "$r_ok
$(views "$v/mr-pushed.json")" "$q_checked
$q_view"
vary mr-nocount.json mr-ci-success.json 'del d["diverged_commits_count"]'
merge_case merge-no-count 1 "devflow: PR 1: it has no diverged_commits_count: no merge request was sent" "$r_ok
$(views "$v/mr-nocount.json")" "$q_checked
$q_view"
merge_case merge-bad-sha 1 "devflow: $q_merge: HTTP 409: SHA does not match HEAD of source branch: *" "$r_ok
$r_ready
$q_merge 409 mr-merge-badsha.json" "$q_checked
$q_view
$q_merge
$q_view"
kept merge-bad-sha

# -- merge: the target moved: one server rebase, and the command ends there --
r_rebase="$q_rebase 202 mr-rebase-202.json"
WANT_PREV=$S1
merge_case merge-moved 10 rebased "$r_ok
$(views mr-moved.json "$v/mr-need-rebase.json" "$v/mr-need-rebase.json" mr-moved-stale.json mr-moved-stale.json mr-moved-unchecked.json)
$r_rebase" "$q_checked
$(times 3 "$q_view")
$q_rebase
$(times 3 "$q_view")"
kept merge-moved

# it moved after the check: the 405 says nothing, the re-read does
WANT_PREV=$S1
merge_case merge-race 10 rebased "$r_ok
$(views "$v/mr-ok.json" mr-moved.json "$v/mr-need-rebase.json" "$v/mr-need-rebase.json" mr-moved-unchecked.json)
$q_merge 405 mr-merge-diverged.json
$r_rebase" "$q_checked
$q_view
$q_merge
$(times 3 "$q_view")
$q_rebase
$q_view"
kept merge-race
merge_case merge-405 1 "devflow: $q_merge: HTTP 405: 405 Method Not Allowed" "$r_ok
$r_ready
$q_merge 405 mr-merge-draft.json" "$q_checked
$q_view
$q_merge
$q_view"

vary mr-old-error.json mr-conflict-error.json "d['sha'] = '$S0'"
vary mr-new-error.json mr-conflict-error.json "d['sha'] = '$S0'; d['merge_error'] = 'Rebase failed: something else'"
rebase_fails() { # rebase_fails <case> <message> <reads after the PUT> <view before the PUT> <views after it...>
    local name=$1 msg=$2 reads=$3
    shift 3
    merge_case "$name" 1 "$msg" "$r_ok
$(views "$v/mr-need-rebase.json" "$@")
$r_rebase" "$q_checked
$(times 2 "$q_view")
$q_rebase
$(times "$reads" "$q_view")"
    kept "$name"
}
could="devflow: PR 1: the server could not rebase it: Rebase failed:"
rebase_fails merge-conflict "$could Rebase locally, resolve all conflicts, then push the branch." 1 "$v/mr-need-rebase.json" "$v/mr-old-error.json"
rebase_fails merge-conflict-again "$could Rebase locally, *" 5 "$v/mr-old-error.json"
rebase_fails merge-conflict-other "$could something else" 1 "$v/mr-old-error.json" "$v/mr-new-error.json"
rebase_fails merge-rebase-hangs "devflow: PR 1: the server rebase has not finished after 8 reads: check the PR" 8 "$v/mr-need-rebase.json"
WANT_PREV=$S1
merge_case merge-old-error-gone 10 rebased "$r_ok
$(views "$v/mr-need-rebase.json" "$v/mr-old-error.json" "$v/mr-old-error.json" "$v/mr-old-error.json" mr-moved-unchecked.json)
$r_rebase" "$q_checked
$(times 2 "$q_view")
$q_rebase
$(times 3 "$q_view")"

# a merge-back branch keeps its merge commit: never rebased, before the merge or after a race
vary mr-back.json mr-ci-success.json 'd["source_branch"] = "2-merge-back"'
vary mr-back-moved.json mr-ci-success.json 'd["source_branch"] = "2-merge-back"; d["detailed_merge_status"] = "need_rebase"; d["diverged_commits_count"] = 1'
prof=$maint
q_back="$q_mr
$q_project
$q_mr
$q_view"
merge_case merge-back-moved 1 "devflow: PR 1: the target main moved past its merge base -- a merge-back PR is never rebased on the server*" "$(mr_routes "$v/mr-back.json")
$(views "$v/mr-back-moved.json")" "$q_back" "merge-asked 1"
merge_case merge-back-race 1 "devflow: $q_merge: HTTP 405: * -- a merge-back PR is never rebased on the server*" "$(mr_routes "$v/mr-back.json")
$(views "$v/mr-back.json" "$v/mr-back-moved.json")
$q_merge 405 mr-merge-diverged.json" "$q_back
$q_merge
$q_view" "merge-asked 1"
prof=

exit "$fail"
