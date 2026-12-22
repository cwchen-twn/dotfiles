#!/bin/bash
# The macbook role's sleep hook against a fake /sys, /proc/modules and stubbed modprobe, sleep, logger and systemctl:
# the driver that is loaded and up, still starting, never finishing, failed, not loaded, briefly busy, and the failed
# hibernation's notification. A mutant of the hook that doesn't wait must fail the suite.
#   scripts/sleep-hook-test.sh [path to the hook]
# The hook runs as a copy with its three absolute paths moved into a scratch dir: it has no override of its own.
# shellcheck disable=SC2016 # the stubs' $ is meant literally
set -euo pipefail

src=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
hook=${1:-$src/ansible/roles/macbook/files/sleep-hook}
[ -f "$hook" ] || { echo "sleep-hook-test: $hook is not a file" >&2 && exit 1; }
tmp=$(mktemp -d)
tmp=$(cd "$tmp" && pwd -P)
trap 'rm -rf "$tmp"' EXIT
failures=0
export FX=$tmp/fx

mkdir -p "$tmp/bin"
sed -e "s|/sys/bus/pci/drivers/brcmfmac|$FX/driver|g" -e "s|/proc/modules|$FX/modules|g" \
    -e "s|/run/dotfiles-sleep-modules|$FX/state|g" "$hook" >"$tmp/hook"
if left=$(grep -v '^[[:space:]]*#' "$tmp/hook" | sed "s|$FX||g" | grep -E '/(sys|proc|run)/'); then
    echo "sleep-hook-test: the hook copy still names the real system: $left" >&2
    exit 1
fi

stub() {
    printf '#!/bin/bash\n%s\n' "$2" >"$tmp/bin/$1"
    chmod +x "$tmp/bin/$1"
}
# The kernel as the logs show it: unloading fails while the card is bound without an interface, and while wcc uses
# brcmfmac; loading brcmfmac binds the card, whose interface comes later.
stub modprobe '
echo "modprobe $*" >>"$FX/calls"
card=$FX/devices/bridge/0000:03:00.0
if [ "$1" = -r ]; then
    if [ -e "$FX/busy" ]; then rm "$FX/busy"; echo "modprobe: FATAL: Module $2 is in use." >&2; exit 1; fi
    if { [ -e "$FX/driver/0000:03:00.0" ] && [ ! -d "$card/net" ]; } ||
        { [ "$2" = brcmfmac ] && grep -q "^brcmfmac_wcc " "$FX/modules"; }; then
        echo "modprobe: FATAL: Module $2 is in use." >&2
        exit 1
    fi
    grep -v "^$2 " "$FX/modules" >"$FX/modules.new"
    mv "$FX/modules.new" "$FX/modules"
    if [ "$2" = brcmfmac ]; then rm -f "$FX/driver/0000:03:00.0"; rm -rf "$card/net"; fi
else
    grep -q "^brcmfmac " "$FX/modules" || { echo "brcmfmac 1 0" >>"$FX/modules"; ln -sfn "$card" "$FX/driver/0000:03:00.0"; }
    grep -q "^$1 " "$FX/modules" || echo "$1 1 0" >>"$FX/modules"
fi'
# Virtual time: the interface and brcmfmac_wcc appear once $FX/up_at seconds have been slept.
stub sleep '
echo "$1" >>"$FX/slept"
if [ -e "$FX/unbind" ]; then
    rm -f "$FX/unbind" "$FX/driver/0000:03:00.0"
fi
[ -f "$FX/up_at" ] || exit 0
if awk -v at="$(cat "$FX/up_at")" "{ s += \$1 } END { exit !(s >= at) }" "$FX/slept"; then
    mkdir -p "$FX/devices/bridge/0000:03:00.0/net/wlp3s0"
    grep -q "^brcmfmac_wcc " "$FX/modules" || echo "brcmfmac_wcc 1 0" >>"$FX/modules"
    rm "$FX/up_at"
fi'
stub logger 'shift 2; echo "$*" >>"$FX/log"'
stub systemctl 'echo "systemctl $*" >>"$FX/calls"'

# fixture: the card up, both modules loaded
fixture() {
    rm -rf "$FX"
    mkdir -p "$FX/driver" "$FX/devices/bridge/power" "$FX/devices/bridge/0000:03:00.0/power" \
        "$FX/devices/bridge/0000:03:00.0/net/wlp3s0"
    echo auto >"$FX/devices/bridge/power/control"
    echo auto >"$FX/devices/bridge/0000:03:00.0/power/control"
    ln -s "$FX/devices/bridge/0000:03:00.0" "$FX/driver/0000:03:00.0"
    printf 'brcmfmac_wcc 1 0\nbrcmfmac 1 1\nbrcmutil 1 1\n' >"$FX/modules"
    : >"$FX/calls"
    : >"$FX/log"
    : >"$FX/slept"
}

run() { # run pre|post ACTION
    SYSTEMD_SLEEP_ACTION=$2 PATH="$tmp/bin:$PATH" sh "$tmp/hook" "$1" suspend-then-hibernate 2>>"$FX/stderr" \
        || fail "$1/$2: the hook exited non-zero"
}

fail() {
    echo "not ok  $case_name: $1" >&2
    failures=$((failures + 1))
}
slept() { awk '{ s += $1 } END { print s + 0 }' "$FX/slept"; }
unloaded() { ! grep -qE '^brcmfmac(_wcc)? ' "$FX/modules"; }
done_case() { [ "$failures" != "$before" ] || echo "ok      $case_name"; }
begin() {
    case_name=$1
    before=$failures
    fixture
}

begin "loaded and up: unloads without waiting, keeps card and bridge powered, reloads"
run pre suspend
unloaded || fail "a module is still loaded"
[ "$(slept)" = 0 ] || fail "waited $(slept) s"
[ "$(cat "$FX/devices/bridge/0000:03:00.0/power/control")" = on ] || fail "card power/control is not on"
[ "$(cat "$FX/devices/bridge/power/control")" = on ] || fail "bridge power/control is not on"
[ "$(tr '\n' ' ' <"$FX/state")" = "brcmfmac_wcc brcmfmac " ] || fail "state file: $(cat "$FX/state")"
: >"$FX/calls"
run post suspend
[ "$(tr '\n' ' ' <"$FX/calls")" = "modprobe brcmfmac_wcc modprobe brcmfmac " ] || fail "post ran: $(cat "$FX/calls")"
[ ! -e "$FX/state" ] || fail "the state file is left"
done_case

begin "still starting (suspend's post, then hibernate's pre at once): waits, then unloads both"
run pre suspend
run post suspend
grep -v '^brcmfmac_wcc ' "$FX/modules" >"$FX/modules.new" && mv "$FX/modules.new" "$FX/modules" # wcc not yet in
echo 6 >"$FX/up_at"
: >"$FX/log"
run pre hibernate
unloaded || fail "a module is still loaded: $(cat "$FX/modules")"
! grep -q 'could not unload' "$FX/log" || fail "logged a failure: $(cat "$FX/log")"
grep -q 'still starting' "$FX/log" || fail "the wait isn't logged"
[ "$(tr '\n' ' ' <"$FX/state")" = "brcmfmac_wcc brcmfmac " ] || fail "state file: $(cat "$FX/state")"
done_case

begin "never finishes starting: bounded wait and retries, then says so"
rm -r "$FX/devices/bridge/0000:03:00.0/net"
run pre hibernate
[ "$(slept)" = 14 ] || fail "slept $(slept) s, want 10 s of wait and 4 s of retries"
grep -q 'no Wi-Fi interface after 10 s' "$FX/log" || fail "the timeout isn't logged"
grep -q 'attempt 5 of 5' "$FX/log" || fail "the last attempt isn't logged"
grep -q 'could not unload brcmfmac_wcc brcmfmac: resume may hang' "$FX/log" || fail "the result isn't logged: $(cat "$FX/log")"
done_case

begin "start-up fails during the wait: card and bridge were already kept powered"
rm -r "$FX/devices/bridge/0000:03:00.0/net"
: >"$FX/unbind"
run pre hibernate
[ "$(cat "$FX/devices/bridge/0000:03:00.0/power/control")" = on ] || fail "card power/control is not on"
[ "$(cat "$FX/devices/bridge/power/control")" = on ] || fail "bridge power/control is not on"
[ "$(slept)" = 0.5 ] || fail "slept $(slept) s"
unloaded || fail "a module is still loaded"
done_case

begin "failed start-up (card not bound): no wait"
rm "$FX/driver/0000:03:00.0"
rm -r "$FX/devices/bridge/0000:03:00.0/net"
run pre suspend
unloaded || fail "a module is still loaded"
[ "$(slept)" = 0 ] || fail "waited $(slept) s"
done_case

begin "not loaded: nothing to do"
rm "$FX/driver/0000:03:00.0"
: >"$FX/modules"
run pre suspend
run post suspend
[ ! -s "$FX/calls" ] || fail "ran: $(cat "$FX/calls")"
[ "$(slept)" = 0 ] || fail "waited $(slept) s"
done_case

begin "busy once: retries"
: >"$FX/busy"
run pre suspend
unloaded || fail "a module is still loaded"
grep -q 'attempt 1 of 5' "$FX/log" || fail "the failure isn't logged"
! grep -q 'resume may hang' "$FX/log" || fail "logged a final failure"
done_case

begin "failed hibernation: post queues the notification, with or without modules to reload"
run pre suspend-after-failed-hibernate
! grep -q systemctl "$FX/calls" || fail "pre started the unit"
run post suspend-after-failed-hibernate
grep -qx 'systemctl start --no-block dotfiles-hibernate-failed.service' "$FX/calls" || fail "no start: $(cat "$FX/calls")"
: >"$FX/calls"
run post suspend-after-failed-hibernate
grep -qx 'systemctl start --no-block dotfiles-hibernate-failed.service' "$FX/calls" || fail "no start without state"
: >"$FX/calls"
run pre hibernate
run post hibernate
! grep -q systemctl "$FX/calls" || fail "post/hibernate started the unit"
done_case

[ "$failures" -eq 0 ] || exit 1

# The suite must notice a hook that doesn't wait.
if [ $# -eq 0 ]; then
    sed 's/^    starting || return 0$/    return 0/' "$hook" >"$tmp/mutant"
    ! cmp -s "$hook" "$tmp/mutant" || { echo "not ok  mutant: the sed changed nothing" >&2 && exit 1; }
    if "$0" "$tmp/mutant" >/dev/null 2>&1; then
        echo "not ok  mutant: a hook that doesn't wait passes the suite" >&2
        exit 1
    fi
    echo "ok      a hook that doesn't wait fails the suite"
fi
