#!/usr/bin/env bash
# The git install script (home/.chezmoiscripts/run_onchange_after_22-git.sh.tmpl) on a fake machine: the rendered
# script with its paths and owner moved into a scratch directory, and stubs for sudo, mise, dpkg-divert and chown.
# Nothing here is privileged and the real /usr/bin/git is never touched (make test/git-install).
set -euo pipefail

if [ "$(uname -s)" != Linux ]; then
    echo "git-install-test: skipped outside Linux (the script is for apt machines)"
    exit 0
fi
# A git hook exports GIT_DIR and friends.
unset "${!GIT_@}"
umask 022

repo=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
FS=$T/fs
failures=0

pin=$(sed -n 's/^"conda:git" = "\([^"]*\)"$/\1/p' "$repo/mise.git.toml")
[ -n "$pin" ] || {
    echo 'git-install-test: no "conda:git" = "<version>" line in mise.git.toml' >&2
    exit 1
}

chezmoi --source "$repo/home" --config "$repo/ci/chezmoi.toml" --persistent-state "$T/state.boltdb" \
    execute-template <"$repo/home/.chezmoiscripts/run_onchange_after_22-git.sh.tmpl" >"$T/rendered.sh"

# replace one assignment of the rendered script; a line that isn't there exactly once fails the run
setvar() {
    local file=$1 name=$2 value=$3
    [ "$(grep -c "^$name=" "$file")" = 1 ] || {
        echo "git-install-test: expected one '$name=' line" >&2
        exit 1
    }
    sed -i "s|^$name=.*|$name=$value|" "$file"
}

grep -qx "version=\"$pin\"" "$T/rendered.sh" || {
    echo "git-install-test: the rendered script does not pin $pin from mise.git.toml" >&2
    exit 1
}

# make_script <version> <owner uid>
make_script() {
    cp "$T/rendered.sh" "$T/script.sh"
    setvar "$T/script.sh" version "\"$1\""
    setvar "$T/script.sh" base "$FS/lib/mise-git"
    setvar "$T/script.sh" top "$FS"
    setvar "$T/script.sh" usr_git "$FS/bin/git"
    setvar "$T/script.sh" root_uid "$2"
}

mkdir "$T/stub"
# sudo runs the command as this user. FAIL and FAIL2 are patterns of commands that fail, KILL of one during which the
# script is terminated.
cat >"$T/stub/sudo" <<'EOF'
#!/usr/bin/env bash
echo "$*" >>"$STUB_LOG"
# shellcheck disable=SC2053  # the right side is a pattern
if [[ -n ${KILL:-} && "$*" == $KILL ]]; then
    kill -TERM "$PPID"
    exit 1
fi
# shellcheck disable=SC2053
if [[ -n ${FAIL:-} && "$*" == $FAIL ]] || [[ -n ${FAIL2:-} && "$*" == $FAIL2 ]]; then
    echo "stub sudo: $* failed" >&2
    exit 1
fi
if [[ -n ${NOOP:-} && "$1" == "$NOOP" ]]; then exit 0; fi
exec "$@"
EOF
printf '#!/bin/sh\nexit 0\n' >"$T/stub/chown"
# mise install --force --shared <dir> conda:git@<version>: a git that names its version. Like conda's, the files are
# group-writable. MISE_MODE breaks it.
cat >"$T/stub/mise" <<'EOF'
#!/usr/bin/env bash
echo "mise $*" >>"$STUB_LOG"
[ "$1 $2 $3" = "install --force --shared" ] || {
    echo "stub mise: unexpected arguments: $*" >&2
    exit 64
}
version=${5#conda:git@}
bin=$4/conda-git/$version/bin
mkdir -p "$bin"
[ "${MISE_MODE:-}" != partial ] || exit 1
said=$version
[ "${MISE_MODE:-}" != wrong ] || said=0.0.0
printf '#!/bin/sh\necho "git version %s"\n' "$said" >"$bin/git"
[ "${MISE_MODE:-}" != broken ] || printf '#!/bin/sh\nexit 127\n' >"$bin/git"
chmod 775 "$bin/git"
EOF
cat >"$T/stub/dpkg-divert" <<'EOF'
#!/usr/bin/env bash
# state: the file $DIVERSION holds where the diverted file goes
if [ "$1" = --truename ]; then
    if [ -f "$DIVERSION" ]; then cat "$DIVERSION"; else echo "$2"; fi
    exit 0
fi
[ "$1 $2 $3" = "--local --rename --divert" ] || exit 64
divert=$4 action=$5 file=$6
case $action in
    --add)
        echo "$divert" >"$DIVERSION"
        mv "$file" "$divert"
        ;;
    --remove)
        if [ -e "$file" ] && [ -e "$divert" ]; then
            echo "stub dpkg-divert: rename involves overwriting $file" >&2
            exit 2
        fi
        [ ! -e "$divert" ] || mv "$divert" "$file"
        rm -f "$DIVERSION"
        ;;
    *) exit 64 ;;
esac
EOF
chmod +x "$T/stub"/*

export STUB_LOG=$T/log DIVERSION=$T/diversion
me=$(id -u)

fresh() {
    rm -rf "$FS" "$DIVERSION"
    mkdir -p "$FS/bin" "$FS/lib"
    printf '#!/bin/sh\necho "git version debian"\n' >"$FS/bin/git"
    chmod 755 "$FS/bin/git"
}

# run [VAR=value ...]: the script with the stubs; sets $rc
run() {
    : >"$STUB_LOG"
    rc=0
    env "PATH=$T/stub:$PATH" "$@" bash "$T/script.sh" >"$T/out" 2>&1 || rc=$?
}

new() { echo "$FS/lib/mise-git/$1/conda-git/$1/bin/git"; }

bad() {
    failures=$((failures + 1))
    echo "FAIL [$case_name]: $*" >&2
    sed 's/^/    /' "$T/out" >&2
}

# the script succeeded and /usr/bin/git is the pinned git, root-only writable, with Debian's diverted
expect_linked() {
    [ "$rc" = 0 ] || bad "exit $rc"
    [ "$(readlink "$FS/bin/git")" = "$(new "$1")" ] || bad "the link is not $(new "$1")"
    [ "$("$FS/bin/git" --version)" = "git version $1" ] || bad "git is not $1"
    [ "$("$FS/bin/git.debian" --version)" = "git version debian" ] || bad "Debian's git was not kept"
    [ -f "$DIVERSION" ] || bad "no diversion"
    [ -z "$(find "$FS/lib/mise-git/$1" ! -type l -perm /022)" ] || bad "group or other can write"
    [ ! -e "$FS/bin/git.new" ] || bad "git.new left behind"
}

# the script failed, and Debian's git is back in its place with no diversion
expect_debian() {
    [ "$rc" != 0 ] || bad "exit 0"
    [ ! -L "$FS/bin/git" ] || bad "git is a link"
    [ "$("$FS/bin/git" --version 2>&1)" = "git version debian" ] || bad "git is not Debian's"
    [ ! -f "$DIVERSION" ] || bad "the diversion is still there"
    [ ! -e "$FS/bin/git.new" ] || bad "git.new left behind"
}

make_script "$pin" "$me"

case_name="fresh machine"
fresh
run
expect_linked "$pin"

case_name="rerun"
run
expect_linked "$pin"
[ ! -s "$STUB_LOG" ] || bad "a rerun called sudo or mise: $(cat "$STUB_LOG")"

case_name="version bump that fails keeps the old link"
make_script 9.9.9 "$me"
run MISE_MODE=partial
[ "$rc" != 0 ] || bad "exit 0"
[ "$("$FS/bin/git" --version)" = "git version $pin" ] || bad "the old git is gone"

case_name="version bump over that leftover"
run
expect_linked 9.9.9
[ -x "$(new "$pin")" ] || bad "the previous version was removed"
grep -q -- '--add' "$STUB_LOG" && bad "diverted again"
make_script "$pin" "$me"

case_name="leftover without a binary"
fresh
mkdir -p "$FS/lib/mise-git/$pin/conda-git/$pin"
run
expect_linked "$pin"
grep -q "^rm -rf -- $FS/lib/mise-git/$pin\$" "$STUB_LOG" || bad "the leftover was not removed"

case_name="working leftover that others can write"
fresh
run
chmod g+w "$(new "$pin")"
run
expect_linked "$pin"
grep -q '^mise ' "$STUB_LOG" || bad "it was reused"

case_name="leftover the user still owns"
fresh
run
rm "$FS/bin/git" "$DIVERSION"
mv "$FS/bin/git.debian" "$FS/bin/git"
make_script "$pin" 12345 # nothing here belongs to this uid, as nothing of the user's belongs to root
run
expect_debian
grep -q '^mise ' "$STUB_LOG" || bad "it was reused"
grep -q 'ln ' "$STUB_LOG" && bad "it was linked"
make_script "$pin" "$me"

case_name="a parent that others can write"
fresh
chmod g+w "$FS/lib"
run
expect_debian

for mode in partial wrong broken; do
    case_name="mise: $mode install"
    fresh
    run MISE_MODE=$mode
    expect_debian
    run
    expect_linked "$pin"
done

for cmd in 'install *' 'chown *' 'chmod *' 'ln *' 'dpkg-divert *--add *' 'mv *'; do
    case_name="failing: sudo $cmd"
    fresh
    run "FAIL=$cmd"
    expect_debian
    run
    expect_linked "$pin"
done

case_name="chmod that changes nothing"
fresh
run NOOP=chmod
expect_debian

case_name="mv fails and dpkg-divert cannot undo"
fresh
run "FAIL=mv *" "FAIL2=dpkg-divert *--remove *"
[ "$rc" != 0 ] || bad "exit 0"
[ "$("$FS/bin/git" --version 2>&1)" = "git version debian" ] || bad "git does not run"

case_name="terminated between the divert and the link"
fresh
run "KILL=mv *"
expect_debian

case_name="a broken link from before, and the reinstall fails"
fresh
run
rm -rf "$FS/lib/mise-git/$pin"
run MISE_MODE=partial
expect_debian

case_name="diverted by someone else"
fresh
echo "$FS/bin/git.other" >"$DIVERSION"
run
[ "$rc" != 0 ] || bad "exit 0"
[ "$("$FS/bin/git" --version)" = "git version debian" ] && [ ! -L "$FS/bin/git" ] || bad "git was changed"

case_name="git is a link nobody diverted"
fresh
mv "$FS/bin/git" "$FS/bin/elsewhere"
ln -s elsewhere "$FS/bin/git"
run
[ "$rc" != 0 ] || bad "exit 0"
[ "$(readlink "$FS/bin/git")" = elsewhere ] || bad "git was changed"

case_name="a pin that is not a version"
fresh
make_script '../x' "$me"
run
expect_debian
[ ! -s "$STUB_LOG" ] || bad "it called sudo or mise"

if [ "$failures" != 0 ]; then
    echo "git-install-test: $failures failure(s)" >&2
    exit 1
fi
echo "git-install-test: ok"
