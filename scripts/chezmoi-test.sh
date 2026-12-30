#!/bin/sh
# Build the whole source state for a fresh machine with every option selected (ci/chezmoi.toml) and apply it
# as a dry run into an empty directory. Catches broken templates, .chezmoiignore and attribute mistakes.
# Encrypted files (no key in CI), externals (network) and scripts (never run here) are left out.
# Also renders home/.chezmoi.toml.tmpl with fixed prompt answers (valid and invalid Claude profile names), and as
# macOS, Ubuntu and arm64, which it refuses.
set -eu

dest=$(mktemp -d)
log=$(mktemp)
cfg=$(mktemp -d) # chezmoi picks the config format from the extension; BSD mktemp has no --suffix
empty_toml=$cfg/empty.toml
out=$cfg/chezmoi.toml
: >"$empty_toml"
trap 'rm -rf "$dest" "$log" "$cfg"' EXIT
mkdir -p build
status=0
chezmoi --source home --config ci/chezmoi.toml --persistent-state build/chezmoistate.boltdb \
    --destination "$dest" --no-tty \
    apply --dry-run --exclude encrypted,externals,scripts >"$log" 2>&1 || status=$?
# the fixture is not generated from .chezmoi.toml.tmpl, so chezmoi always warns about that: drop the line
grep -v 'config file template has changed' "$log" >&2 || true

# The config template only prompts, so the apply above never renders it. Prompt keys are the prompt text and the
# flag value is CSV (the profile prompt has a comma, so it is quoted). An empty *.toml stands in for the config.
prompt='Extra Claude Code profiles (comma-separated names, empty for none)'
render_config() { # <profiles> [chezmoi flag ...]
    profiles=$1
    shift
    chezmoi execute-template --init --source home --config "$empty_toml" \
        --persistent-state build/chezmoistate.boltdb \
        --promptString "\"$prompt=$profiles\"" --promptMultichoice "Extras=claude-code" "$@" \
        <home/.chezmoi.toml.tmpl >"$out" 2>"$log"
}
if render_config work; then
    if ! chezmoi --source home --config "$out" --persistent-state build/chezmoistate.boltdb data --format json 2>&1 | tr -d ' \n' \
        | grep -qF '"claudeProfiles":["work"]'; then
        echo 'chezmoi.toml.tmpl: output does not parse or claudeProfiles is not ["work"]' >&2
        status=1
    fi
else
    cat "$log" >&2
    echo 'chezmoi.toml.tmpl: render failed with a valid profile name' >&2
    status=1
fi
for bad in main 'a b'; do
    if render_config "$bad"; then
        echo "chezmoi.toml.tmpl: profile name '$bad' was accepted" >&2
        status=1
    fi
done
# The valid render above is the supported system, Debian on amd64. Each of these differs from it in one field, and
# the guard (.chezmoitemplates/supported-system) must refuse it: a failure for another reason doesn't count.
refused() { # <os> <arch> <os-release id>
    if render_config work --override-data "{\"chezmoi\":{\"os\":\"$1\",\"arch\":\"$2\",\"osRelease\":{\"id\":\"$3\"}}}"; then
        echo "chezmoi.toml.tmpl: $1 $2 $3 was accepted" >&2
        status=1
    elif ! grep -qF 'only Debian on amd64 is supported' "$log"; then
        cat "$log" >&2
        echo "chezmoi.toml.tmpl: $1 $2 $3 failed, but not with the guard's message" >&2
        status=1
    fi
}
refused darwin amd64 debian
refused linux amd64 ubuntu
refused linux arm64 debian
exit "$status"
