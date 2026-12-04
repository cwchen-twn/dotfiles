#!/bin/bash
# Every stack snippet in the makefile skill's templates/ defines the seven contract targets that Makefile.base fans
# out to $(addsuffix /<target>,$(STACKS)): a snippet missing one breaks `make init` or `make audit` in the repo that
# pastes it. The stack is the prefix of the first target on the snippet's first .PHONY line. A snippet that is not a
# stack is named in NOT_STACKS; any other snippet whose stack can't be read is an error, not a skip.
set -euo pipefail

dir=${1:-home/dot_config/agents/skills/makefile/templates}
NOT_STACKS=(release.mk)
TARGETS=(init tidy lint test audit build updatedep)

shopt -s nullglob
snippets=("$dir"/*.mk)
if [ ${#snippets[@]} -eq 0 ]; then
    echo "check-stack-snippets: no *.mk in $dir" >&2
    exit 1
fi

fail=0
for f in "${snippets[@]}"; do
    name=${f##*/}
    for skip in "${NOT_STACKS[@]}"; do
        [ "$name" = "$skip" ] && continue 2
    done
    first=$(sed -n 's/^\.PHONY:[[:space:]]*\([^[:space:]]*\).*/\1/p' "$f" | head -n 1)
    stack=${first%%/*}
    if [ -z "$first" ] || [ "$stack" = "$first" ]; then
        echo "$f: no .PHONY line starting with <stack>/<target>, so its stack can't be read" >&2
        fail=1
        continue
    fi
    for t in "${TARGETS[@]}"; do
        # -n prints the recipe instead of running it; a missing rule fails with "No rule to make target".
        if ! out=$(make --no-print-directory -n -f "$f" "$stack/$t" 2>&1 >/dev/null); then
            echo "$f: $stack/$t: ${out:-make failed}" >&2
            fail=1
        fi
    done
done
exit $fail
