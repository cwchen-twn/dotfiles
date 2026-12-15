#!/usr/bin/env bash
# Logs how the harness is used, one JSONL line per event, to
# ${CLAUDE_HARNESS_LOG_DIR:-${XDG_STATE_HOME:-~/.local/state}/claude-harness}/YYYY-MM.jsonl (local only, never in a repo).
# Wired in settings.json for InstructionsLoaded, PreToolUse (Skill), UserPromptExpansion, PostToolUse (Read),
# PermissionRequest, PermissionDenied and PostToolUseFailure. Our own hooks call `harness-log.sh decision <hook>
# <decision>` on the hook JSON when they deny or report.
# Fail-open: always exits 0 and prints nothing (stdout of some events is read as a decision); a missing jq, bad JSON or
# an unwritable dir only skips the line. It never logs a tool's response, a prompt, a plan or a slash command's
# arguments: a tool input other than a Bash command or a path is logged as its key list, a failure's error as its
# first line only (the rest is the command's output), and a credential-looking value is masked.

main() {
    local mode=${1:-} hook=${2:-} decision=${3:-} input dir file cwd repo now top
    command -v jq >/dev/null 2>&1 || return 0
    input=$(cat) || return 0
    jq -e 'type == "object"' >/dev/null 2>&1 <<<"$input" || return 0
    cwd=$(jq -r '.cwd // empty' <<<"$input") || return 0
    repo=
    if [[ -n $cwd ]] && top=$(git -C "$cwd" rev-parse --path-format=absolute --git-common-dir 2>/dev/null); then
        repo=${top%/.git}
    fi
    now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
    local line
    line=$(jq -c --arg mode "$mode" --arg hook "$hook" --arg decision "$decision" --arg repo "$repo" --arg now "$now" '
        def cap: if type == "string" then .[:300] else . end;
        # Mask the value after a credential-looking name: TOKEN=x, Authorization: Bearer x, ?api_key=x.
        def redact: if type == "string" then
            gsub("(?<k>(authorization:\\s*(bearer|basic|token)|[a-z0-9_-]*(token|secret|password|passwd|api[_-]?key))[=: ]+)[^\\s&\"]+";
                "\(.k)***"; "i") else . end;
        def summary: (.tool_input // {}) as $i
            | ((if .tool_name == "Bash" then $i.command else null end)
                // $i.file_path // $i.notebook_path // $i.path // $i.url // $i.pattern
                // ("{" + ($i | keys | join(",")) + "}")) | redact | cap;
        . as $in
        | (if $mode == "decision" then "HookDecision" else (.hook_event_name // "unknown") end) as $ev
        | {time: $now, event: $ev, session: (.session_id // ""), repo: $repo, cwd: (.cwd // "")} as $base
        | if $mode == "decision" then
            $base + {hook: $hook, decision: $decision, on: (.hook_event_name // ""), tool: (.tool_name // ""), input: summary}
          elif $ev == "InstructionsLoaded" then
            $base + {file: (.file_path // ""), memory_type: (.memory_type // ""), load_reason: (.load_reason // "")}
            + (if .parent_file_path then {parent: .parent_file_path} else {} end)
            + (if .trigger_file_path then {trigger: .trigger_file_path} else {} end)
          elif $ev == "PreToolUse" then
            if .tool_name == "Skill" then $base + {skill: (.tool_input.skill // "" | cap)} else empty end
          elif $ev == "UserPromptExpansion" then
            $base + {expansion_type: (.expansion_type // ""), command_name: (.command_name // ""), command_source: (.command_source // "")}
          elif $ev == "PostToolUse" then
            ((.tool_input.file_path // "") | capture("/skills/(?<skill>[^/]+)/references/(?<ref>.+)$")?) as $m
            | if .tool_name == "Read" and $m != null then $base + {skill: $m.skill, file: (.tool_input.file_path | cap)} else empty end
          elif $ev == "PermissionRequest" then
            $base + {tool: (.tool_name // ""), input: summary}
          elif $ev == "PostToolUseFailure" then
            $base + {tool: (.tool_name // ""), input: summary, error: ((.error // "") | split("\n")[0] | redact | cap), is_interrupt: (.is_interrupt // false)}
          elif $ev == "PermissionDenied" then
            $base + {tool: (.tool_name // ""), input: summary, reason: ((.reason // "") | redact | cap), keys: (keys)}
          else
            $base + {keys: (keys)}
          end' <<<"$input" 2>/dev/null) || return 0
    [[ -n $line ]] || return 0
    dir=${CLAUDE_HARNESS_LOG_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/claude-harness}
    umask 077
    mkdir -p "$dir" 2>/dev/null || return 0
    file=$dir/$(date -u +%Y-%m).jsonl
    printf '%s\n' "$line" >>"$file" 2>/dev/null || return 0
}

main "$@" >/dev/null 2>&1 || true
exit 0
