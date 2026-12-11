#!/usr/bin/env bash
# PreToolUse hook for Bash: asks before a `git push` of a tag, or of the repo's default or maintenance branch, in every
# repo, so a repo needs no push ask rules of its own (git-flow skill, §5 "Permission rules in the repo"). A hook "ask"
# prompts even when the global allow rule `git push origin *` matches. It reads the profile (`## Git profile` in
# CLAUDE.md or AGENTS.md) when the push runs, and asks git whether a name is a tag.
# Reads the hook JSON on stdin. No output and exit 0 lets the call through; it fails toward ask, never toward silence:
# whatever it cannot read confidently (`$`, a backtick, an unpaired quote, a glob, a `cd`, a flag with a value) asks.
set -euo pipefail

emit() { # emit <reason>: ask with the reason, through jq when it works
    if command -v jq >/dev/null 2>&1; then
        jq -n --arg r "$1" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "ask", permissionDecisionReason: $r}}'
    else
        printf '%s\n' '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"push-guard: jq is missing, cannot read the command"}}'
    fi
    exit 0
}
trap 'emit "push-guard failed (line $LINENO: $BASH_COMMAND): asking instead of letting the push through"' ERR

input=$(cat)
# Cheap early exit for every Bash call that has no git ... push in it (before jq or git run).
[[ $input == *git*push* ]] || exit 0

cmd=$(jq -r '.tool_input.command // empty' <<<"$input")
cwd=$(jq -r '.cwd // empty' <<<"$input")
[[ $cmd == *git*push* ]] || exit 0
[[ -n $cwd ]] || cwd=$PWD
[[ $cmd == *'$'* || $cmd == *'`'* ]] && emit "push-guard: a \$ or backtick in a command with git push: cannot tell what is pushed"

nl=$'\n'
# Segments: split on ; & | and newline. Only a segment with git ... push in it is read.
segments=${cmd//[;&|]/$nl}
found=0
dir=$cwd
args=()
while IFS= read -r seg; do
    [[ $seg == *git*push* ]] || continue
    # Words with quotes and backslashes dropped, so 'git' push and bash -c "git push ..." read as git push.
    read -r -a tok <<<"${seg//[\"\'\\]/}" || true
    n=${#tok[@]}
    i=0
    while ((i < n)); do
        t=${tok[i]}
        [[ $t == git || $t == */git ]] && break
        i=$((i + 1))
    done
    ((i < n)) || continue
    i=$((i + 1))
    segdir=$cwd
    while ((i < n)); do
        t=${tok[i]}
        case $t in
            push) break ;;
            -C)
                ((i + 1 < n)) || emit "push-guard: git -C without a directory"
                d=${tok[i + 1]}
                [[ $d =~ ^[A-Za-z0-9._/-]+$ ]] || emit "push-guard: cannot read the directory of git -C: $d"
                [[ $d == /* ]] && segdir=$d || segdir=$segdir/$d
                i=$((i + 2))
                ;;
            -c)
                i=$((i + 2))
                ;;
            --git-dir* | --work-tree* | --exec-path*)
                emit "push-guard: git option $t changes the repository: cannot tell what is pushed"
                ;;
            -*) i=$((i + 1)) ;;
            *) break ;;
        esac
    done
    ((i < n)) && [[ ${tok[i]} == push ]] || continue
    ((found == 0)) || emit "push-guard: more than one git push in one command: push in a Bash call of its own"
    found=1
    dir=$segdir
    # Quotes must pair; paired quotes are dropped from the words.
    q=${seg//[^\"]/}
    s=${seg//[^\']/}
    if ((${#q} % 2 || ${#s} % 2)); then
        emit "push-guard: an unpaired quote in the git push command: cannot tell what is pushed"
    fi
    args=("${tok[@]:i+1}")
done <<<"$segments"
((found)) || exit 0

[[ $cmd =~ (^|[[:space:];\&|])cd([[:space:]]|$) ]] && emit "push-guard: a cd in the same command as git push: cannot tell which repo is pushed"

[[ -d $dir ]] || emit "push-guard: the repo directory $dir does not exist: cannot tell what is pushed"
top=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null) || emit "push-guard: $dir is not in a git repo: cannot tell what is pushed"

# Words after push: flags, then the remote, then refspecs.
refs=()
remote_seen=0
j=0
while ((j < ${#args[@]})); do
    a=${args[j]//[\"\']/}
    case $a in
        -o | --push-option | --repo | --receive-pack | --exec | -o* | --push-option=* | --repo=* | --receive-pack=* | --exec=*)
            emit "push-guard: git push $a takes a value or changes the remote: cannot tell what is pushed"
            ;;
        --tags | --follow-tags | --all | --mirror | --branches | --prune)
            emit "push-guard: git push $a pushes every tag or branch it matches"
            ;;
        -*) ;;
        *)
            if ((remote_seen)); then refs+=("$a"); else remote_seen=1; fi
            ;;
    esac
    j=$((j + 1))
done

# Protected branch names from the profile; the origin/HEAD branch when the profile gives none.
default=
maint=
if grep -qs '^## Git profile' "$top/CLAUDE.md" "$top/AGENTS.md"; then
    # (sed exits 2 when one of the two files is missing, after printing the other's match: don't let that clear it.)
    default=$({ sed -n 's/^default-branch:[[:space:]]*\([^[:space:]#]*\).*/\1/p' "$top/CLAUDE.md" "$top/AGENTS.md" 2>/dev/null || true; } | head -n1)
    maint=$({ sed -n 's/^maintenance-branch:[[:space:]]*\([^[:space:]#]*\).*/\1/p' "$top/CLAUDE.md" "$top/AGENTS.md" 2>/dev/null || true; } | head -n1)
fi
if [[ -z $default ]]; then
    default=$(git -C "$top" symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null || true)
    default=${default#origin/}
fi
[[ $default == none ]] && default=
[[ $maint == none ]] && maint=
current=$(git -C "$top" symbolic-ref --short -q HEAD 2>/dev/null || true)

is_tag() { # is_tag <name>: 0 tag, 1 not; any other git status is an error
    local rc=0
    git -C "$top" show-ref --verify --quiet "refs/tags/$1" || rc=$?
    ((rc == 0)) && return 0
    ((rc == 1)) && return 1
    emit "push-guard: git show-ref failed (status $rc) for $1"
}

check() { # check <name>: ask when it is protected
    local name=$1
    name=${name#+}
    # A tag destination asks even when the tag doesn't exist locally yet (sha:refs/tags/v2 creates it).
    [[ $name == refs/tags/* ]] && emit "push-guard: $name is a tag ref: pushing a tag may deploy"
    name=${name#refs/heads/}
    case $name in
        refs/* | heads/* | tags/* | remotes/*) emit "push-guard: cannot tell which ref $name names" ;;
    esac
    [[ -n $name ]] || return 0
    if [[ $name == *[\*\?\[]* ]]; then emit "push-guard: a glob in the refspec ($name): cannot tell what is pushed"; fi
    [[ $name =~ ^[A-Za-z0-9._/@^~-]+$ ]] || emit "push-guard: cannot read the ref name $name"
    [[ $name == HEAD ]] && name=$current
    [[ -n $name ]] || return 0
    if is_tag "$name"; then emit "push-guard: $name is a tag: pushing a tag may deploy"; fi
    if [[ -n $default && $name == "$default" ]]; then emit "push-guard: $name is the default branch"; fi
    if [[ -n $maint && $name == "$maint" ]]; then emit "push-guard: $name is the maintenance branch"; fi
    return 0
}

if ((${#refs[@]} == 0)); then
    # No refspec: pushes the current branch (to its upstream).
    check "${current:-HEAD}"
    exit 0
fi
for r in "${refs[@]}"; do
    src=${r%%:*}
    dst=
    [[ $r == *:* ]] && dst=${r#*:}
    check "$src"
    [[ -z $dst ]] || check "$dst"
done
exit 0
