#!/usr/bin/env bash
# The harness-log hook writes one JSONL line per captured event (fixtures in scripts/fixtures/harness-log/, real
# captures from claude 2.1.347 with paths sanitized), none for a Read outside a skill's references/, and stays fail-open:
# exit 0 and no output on bad input, an unwritable dir or a missing jq. A mutant that never writes must fail the suite.
#   scripts/check-harness-log.sh [path to the hook]
# shellcheck disable=SC2016 # the jq tests and the mutant's sed hold literal $
set -euo pipefail

while IFS= read -r v; do unset "$v"; done < <(compgen -e | grep '^GIT_' || true)

hook=${1:-home/dot_claude/hooks/executable_harness-log.sh}
fxdir=$(cd "$(dirname "$0")" && pwd)/fixtures/harness-log
[[ -f $hook ]] || { echo "check-harness-log: $hook is not a file" >&2 && exit 1; }
[[ -d $fxdir ]] || { echo "check-harness-log: $fxdir is not a dir" >&2 && exit 1; }
command -v jq >/dev/null || { echo "check-harness-log: jq is missing" >&2 && exit 1; }
hook=$(cd "$(dirname "$hook")" && pwd)/$(basename "$hook")
bash_bin=$(command -v bash)

tmp=$(mktemp -d "${TMPDIR:-/tmp}/harness-log.XXXXXX")
trap 'chmod -R u+rwx "$tmp" 2>/dev/null; rm -rf "$tmp"' EXIT
if git -C "$tmp" rev-parse --git-dir >/dev/null 2>&1; then
    echo "check-harness-log: $tmp is inside a git repo; set TMPDIR to a dir outside one" >&2
    exit 1
fi
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
export HOME=$tmp/home XDG_STATE_HOME=$tmp/home/state # nothing may reach the real ~/.local/state
mkdir -p "$HOME"
fails=0
fail() {
    echo "FAIL $*" >&2
    fails=$((fails + 1))
}

# expect <fixture name> <line count> [jq test on the line]: the expected set is the directory, see the coverage loop.
declare -A want_n want_t
expect() {
    want_n[$1]=$2
    want_t[$1]=${3:-true}
}
expect instructions-project-nested 1 '.event == "InstructionsLoaded" and .load_reason == "nested_traversal" and .memory_type == "Project" and (.trigger | endswith("executable_plan-merge-line.sh"))'
expect instructions-project-session-start 1 '.load_reason == "session_start" and (.file | endswith("/CLAUDE.md"))'
expect instructions-user-include 1 '.load_reason == "include" and (.parent | endswith("CLAUDE.md")) and (.file | endswith("RTK.md"))'
expect instructions-user-path-glob 1 '.load_reason == "path_glob_match" and (.file | endswith("claude-config.md")) and .memory_type == "User"'
expect instructions-user-session-start 1 '.load_reason == "session_start" and .memory_type == "User"'
expect permissionrequest 1 '.event == "PermissionRequest" and .tool == "Bash" and (.input | startswith("touch "))'
expect posttooluse-read-other 0
expect posttooluse-read-reference 1 '.event == "PostToolUse" and .skill == "probe-skill" and (.file | endswith("/references/ref.md"))'
expect posttoolusefailure-bash 1 '.event == "PostToolUseFailure" and .tool == "Bash" and .error == "Exit code 1" and .input == "false" and .is_interrupt == false'
# A real failure whose error carries the command's output after the exit line: only the exit line is kept.
expect posttoolusefailure-bash-output 1 '.event == "PostToolUseFailure" and .error == "Exit code 6" and (.input | startswith("rtk curl"))'
expect pretooluse-skill 1 '.event == "PreToolUse" and .skill == "probe-skill"'
expect userpromptexpansion 1 '.event == "UserPromptExpansion" and .command_name == "probe-skill" and .command_source == "projectSettings" and .expansion_type == "slash_command"'

# run <dir> <stdin file> [args]: the hook's output and exit status are asserted by the caller.
run() {
    local d=$1 in=$2
    shift 2
    CLAUDE_HARNESS_LOG_DIR=$d "$hook" "$@" <"$in" 2>&1
}
lines() { cat "$1"/*.jsonl 2>/dev/null || true; }

# The hook is run as a file named executable_harness-log.sh: chezmoi's prefix is no matter to bash.
chmod +x "$hook" 2>/dev/null || true

for f in "$fxdir"/*.json; do
    name=$(basename "$f" .json)
    if [[ -z ${want_n[$name]:-} ]]; then
        fail "$name: fixture has no expectation in $0"
        continue
    fi
    d=$tmp/log-$name
    rc=0
    out=$(run "$d" "$f") || rc=$?
    ((rc == 0)) && [[ -z $out ]] || fail "$name: wanted exit 0 and no output, got $rc: $out"
    got=$(lines "$d" | wc -l)
    if ((got != want_n[$name])); then
        fail "$name: wanted ${want_n[$name]} lines, got $got"
        continue
    fi
    if ((got == 1)); then
        line=$(lines "$d")
        jq -e --arg s "$(jq -r .session_id "$f")" '(.time | test("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]{8}Z$")) and .session == $s and has("repo") and has("cwd")' <<<"$line" >/dev/null || fail "$name: common fields wrong: $line"
        jq -e "${want_t[$name]}" <<<"$line" >/dev/null || fail "$name: fields wrong: $line"
        if grep -Eq 'tool_response|command_args|"prompt"|reference body|"hello' <<<"$line"; then fail "$name: line holds a response, a prompt or args: $line"; fi
    fi
done
# Every expectation names a fixture that exists.
for name in "${!want_n[@]}"; do [[ -f $fxdir/$name.json ]] || fail "$name: expectation without a fixture"; done

# The file lives under the log dir as YYYY-MM.jsonl with mode 600, the dir 700.
d=$tmp/log-pretooluse-skill
mode() { stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1"; } # GNU, then BSD (macOS)
[[ $(mode "$d") == 700 ]] || fail "log dir mode is $(mode "$d"), not 700"
[[ -f $d/$(date -u +%Y-%m).jsonl && $(mode "$d/$(date -u +%Y-%m).jsonl") == 600 ]] || fail "log file is not YYYY-MM.jsonl with mode 600"

# repo is the main checkout's top, also for a linked worktree; empty outside a repo.
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
git init -q -b main "$tmp/repo"
git -C "$tmp/repo" commit -q --allow-empty -m init
git -C "$tmp/repo" worktree add -q -b wt "$tmp/repo/.claude/worktrees/wt"
mkdir -p "$tmp/plain"
for c in "$tmp/repo/.claude/worktrees/wt:$tmp/repo" "$tmp/repo:$tmp/repo" "$tmp/plain:"; do
    jq --arg c "${c%%:*}" '.cwd = $c' "$fxdir/pretooluse-skill.json" >"$tmp/in.json"
    rm -rf "$tmp/log-repo"
    run "$tmp/log-repo" "$tmp/in.json" >/dev/null || true
    got=$(lines "$tmp/log-repo" | jq -r .repo)
    [[ $got == "${c#*:}" ]] || fail "repo of ${c%%:*}: wanted '${c#*:}', got '$got'"
done

# A long command is bounded.
jq -n --arg c "$(head -c 2000 /dev/zero | tr '\0' x)" '{hook_event_name: "PermissionRequest", session_id: "s", cwd: "/", tool_name: "Bash", tool_input: {command: $c}}' >"$tmp/in.json"
rm -rf "$tmp/log-long"
run "$tmp/log-long" "$tmp/in.json" >/dev/null || true
[[ $(lines "$tmp/log-long" | jq -r '.input | length') == 300 ]] || fail "a 2000-char command is not cut to 300"

# Decision mode: a HookDecision line with the hook and its decision.
rm -rf "$tmp/log-dec"
rc=0
out=$(run "$tmp/log-dec" "$fxdir/pretooluse-skill.json" decision main-worktree-guard deny) || rc=$?
((rc == 0)) && [[ -z $out ]] || fail "decision: wanted exit 0 and no output, got $rc: $out"
jq -e '.event == "HookDecision" and .hook == "main-worktree-guard" and .decision == "deny" and .on == "PreToolUse" and .tool == "Skill"' <<<"$(lines "$tmp/log-dec")" >/dev/null || fail "decision: wrong line: $(lines "$tmp/log-dec")"

# A credential-looking value in a command is masked; the rest of the command stays.
for c in 'GITEA_TOKEN=abc123 tea pr create|GITEA_TOKEN=*** tea pr create' \
    'curl -H "Authorization: Bearer xyz.789" "https://x/y?api_key=k1&b=2"|curl -H "Authorization: Bearer ***" "https://x/y?api_key=***&b=2"' \
    'mysql --password=hunter2 db|mysql --password=*** db' 'git status --short|git status --short'; do
    jq -n --arg c "${c%%|*}" '{hook_event_name: "PermissionRequest", session_id: "s", cwd: "/", tool_name: "Bash", tool_input: {command: $c}}' >"$tmp/in.json"
    rm -rf "$tmp/log-redact"
    run "$tmp/log-redact" "$tmp/in.json" >/dev/null || true
    got=$(lines "$tmp/log-redact" | jq -r .input)
    [[ $got == "${c#*|}" ]] || fail "redact: wanted '${c#*|}', got '$got'"
done

# A tool input that is neither a Bash command nor a path is logged as its key list, never its text (a plan here).
jq -n '{hook_event_name: "PreToolUse", session_id: "s", cwd: "/", tool_name: "ExitPlanMode", tool_input: {plan: "secret plan text"}}' >"$tmp/in.json"
rm -rf "$tmp/log-plan"
run "$tmp/log-plan" "$tmp/in.json" decision plan-merge-line deny >/dev/null || true
[[ $(lines "$tmp/log-plan" | jq -r .input) == "{plan}" ]] || fail "plan decision: wanted input {plan}, got: $(lines "$tmp/log-plan")"
lines "$tmp/log-plan" | grep -q 'secret plan' && fail "plan decision: the plan text was logged"

# PermissionDenied was not captured (the classifier did not deny in the probe): a SYNTHETIC input only proves the
# generic path logs tool, input, reason and the key list instead of crashing.
jq -n '{hook_event_name: "PermissionDenied", session_id: "s", cwd: "/", tool_name: "Bash", tool_input: {command: "rm x"}, reason: "synthetic"}' >"$tmp/in.json"
rm -rf "$tmp/log-denied"
run "$tmp/log-denied" "$tmp/in.json" >/dev/null || true
jq -e '.event == "PermissionDenied" and .tool == "Bash" and .reason == "synthetic" and .input == "rm x" and (.keys | index("reason"))' <<<"$(lines "$tmp/log-denied")" >/dev/null || fail "synthetic PermissionDenied: wrong line: $(lines "$tmp/log-denied")"

# Fail-open: exit 0, no output, no line.
quiet() { # quiet <name> <log dir> <stdin file> [env command prefix...]
    local name=$1 d=$2 in=$3 rc=0 out
    shift 3
    out=$(CLAUDE_HARNESS_LOG_DIR=$d "$@" "$hook" <"$in" 2>&1) || rc=$?
    ((rc == 0)) && [[ -z $out ]] || fail "$name: wanted exit 0 and no output, got $rc: $out"
    [[ -z $(lines "$d") ]] || fail "$name: wrote a line: $(lines "$d")"
}
: >"$tmp/empty"
echo '{not json' >"$tmp/bad"
echo '[1,2]' >"$tmp/array"
quiet empty-stdin "$tmp/log-e" "$tmp/empty" env
quiet bad-json "$tmp/log-b" "$tmp/bad" env
quiet json-array "$tmp/log-a" "$tmp/array" env
# an unwritable dir: a file where the dir should be
echo x >"$tmp/notadir"
quiet unwritable "$tmp/notadir/sub" "$fxdir/pretooluse-skill.json" env
# jq missing from PATH
mkdir -p "$tmp/nopath"
rc=0
out=$(CLAUDE_HARNESS_LOG_DIR=$tmp/log-nojq env PATH="$tmp/nopath" "$bash_bin" "$hook" <"$fxdir/pretooluse-skill.json" 2>&1) || rc=$?
((rc == 0)) && [[ -z $out && ! -e $tmp/log-nojq ]] || fail "no jq: wanted exit 0, no output, no dir; got $rc: $out"

# Without CLAUDE_HARNESS_LOG_DIR the log goes under XDG_STATE_HOME, never into the cwd or the repo.
"$hook" <"$fxdir/pretooluse-skill.json" >/dev/null 2>&1 || true
[[ -f $XDG_STATE_HOME/claude-harness/$(date -u +%Y-%m).jsonl ]] || fail "default log dir under XDG_STATE_HOME was not used"

if [[ -z ${HARNESS_LOG_MUTANT:-} ]]; then
    if ((fails > 0)); then
        echo "check-harness-log: $fails failure(s)" >&2
        exit 1
    fi
    # The mutant never writes: the suite must fail against it.
    mutant=$tmp/mutant/executable_harness-log.sh
    mkdir -p "$tmp/mutant"
    sed 's|printf .%s\\n. "\$line" >>"\$file"|true|' "$hook" >"$mutant"
    cmp -s "$hook" "$mutant" && { echo "check-harness-log: the mutant sed matched nothing" >&2 && exit 1; }
    chmod +x "$mutant"
    if HARNESS_LOG_MUTANT=1 "$0" "$mutant" >/dev/null 2>&1; then
        echo "check-harness-log: the suite passed against a hook that never writes" >&2
        exit 1
    fi
    echo "check-harness-log: ok"
else
    ((fails == 0)) || exit 1
fi
