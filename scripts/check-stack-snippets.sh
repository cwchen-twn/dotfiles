#!/bin/bash
# Every stack snippet in the makefile skill's templates/ has a rule for each contract target that Makefile.base fans
# out as $(addsuffix /<target>,$(STACKS)): a snippet missing one breaks `make init` or `make audit` in the repo that
# pastes it. The targets are read from Makefile.base, so the two can't drift apart. A snippet's stack is the prefix of
# the first .PHONY entry named <stack>/<contract target> (helper entries like test/e2e or run/live don't count).
# The `# Contract targets:` line of Makefile.base, which agents-doctor reads (#416), names only targets that
# Makefile.base defines as rules; a missing line or an undefined target is an error.
# A snippet that is not a stack is named in NOT_STACKS; any other snippet whose stack can't be read is an error.
set -euo pipefail

dir=${1:-home/dot_config/agents/skills/makefile/templates}
NOT_STACKS=(release.mk)

if [ ! -f "$dir/Makefile.base" ]; then
    echo "check-stack-snippets: no Makefile.base in $dir" >&2
    exit 1
fi
# shellcheck disable=SC2016 # the $( ) in the pattern is literal Makefile text
mapfile -t TARGETS < <(sed -n 's/.*\$(addsuffix \/\([a-z]*\),\$(STACKS)).*/\1/p' "$dir/Makefile.base")
if [ ${#TARGETS[@]} -eq 0 ]; then
    echo "check-stack-snippets: no \$(addsuffix /<target>,\$(STACKS)) fan-out read from $dir/Makefile.base" >&2
    exit 1
fi
verbs="${TARGETS[*]}"

fail=0
contract=$(sed -n 's/^# Contract targets: *//p' "$dir/Makefile.base")
if [ -z "$contract" ]; then
    echo "check-stack-snippets: no '# Contract targets: ...' line in $dir/Makefile.base" >&2
    exit 1
fi
for t in $contract; do
    if ! grep -qE "^$t:" "$dir/Makefile.base"; then
        echo "$dir/Makefile.base: contract target $t has no rule" >&2
        fail=1
    fi
done

shopt -s nullglob
snippets=("$dir"/*.mk)
if [ ${#snippets[@]} -eq 0 ]; then
    echo "check-stack-snippets: no *.mk in $dir" >&2
    exit 1
fi

for f in "${snippets[@]}"; do
    name=${f##*/}
    for skip in "${NOT_STACKS[@]}"; do
        [ "$name" = "$skip" ] && continue 2
    done
    stack=
    # shellcheck disable=SC2013 # .PHONY entries are words, not lines
    for entry in $(sed -n 's/^\.PHONY:\(.*\)/\1/p' "$f"); do
        case " $verbs " in *" ${entry#*/} "*)
            [ "$entry" != "${entry#*/}" ] && stack=${entry%%/*} && break
            ;;
        esac
    done
    if [ -z "$stack" ]; then
        echo "$f: no .PHONY entry named <stack>/<contract target>, so its stack can't be read" >&2
        fail=1
        continue
    fi
    for t in "${TARGETS[@]}"; do
        # A rule line names the target before its colon; a .PHONY entry alone is no rule (make -n would pass it).
        if ! grep -qE "^([^.#[:space:]][^:=]*[[:space:]])?$stack/$t([[:space:]][^:=]*)?:" "$f"; then
            echo "$f: no rule for $stack/$t" >&2
            fail=1
        fi
    done
done
exit $fail
