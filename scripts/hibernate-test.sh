#!/bin/bash
# install/debian/hibernate.sh on a fake machine (7845 MB of RAM, a 7.9 GB swap partition, so the swap file must be
# 24576 MB): the upgrade from resume-on-the-partition, a rerun, an existing smaller file, failing swapoff and
# fallocate, a full disk and a partition that is big enough. The script runs as a copy with its absolute paths moved
# into a scratch dir and its system commands stubbed: it has no override of its own. Linux only (GNU stat, truncate).
# shellcheck disable=SC2016 # the stubs' $ is meant literally
set -euo pipefail

[ "$(uname)" = Linux ] || {
    echo "skip    hibernate.sh is Linux only"
    exit 0
}
src=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
tmp=$(mktemp -d)
tmp=$(cd "$tmp" && pwd -P)
trap 'rm -rf "$tmp"' EXIT
failures=0
export FX=$tmp/fx

mkdir -p "$tmp/bin"
sed -e "s|/proc/meminfo|$FX/meminfo|g" -e "s|/etc/|$FX/etc/|g" -e "s|/swapfile|$FX/swapfile|g" \
    -e "s|/sys/power/|$FX/power/|g" -e "s|/var/lib/|$FX/var/|g" "$src/install/debian/hibernate.sh" >"$tmp/hibernate.sh"
if left=$(grep -v '^[[:space:]]*#' "$tmp/hibernate.sh" | sed "s|${FX}[^ \"'|)]*||g" | grep -E '/(etc|proc|sys|var|swapfile)'); then
    echo "hibernate-test: the script copy still names the real system: $left" >&2
    exit 1
fi

stub() {
    printf '#!/bin/bash\n%s\n' "$2" >"$tmp/bin/$1"
    chmod +x "$tmp/bin/$1"
}
stub id 'echo 0'
stub lsblk '
case $* in
    *MAJ:MIN*) echo " 259:3" ;;
    *) echo "/dev/fake0p2 ext4 990692507648"; echo "/dev/fake0p3 swap $(cat "$FX/partsize")"; echo "/dev/zram0 swap 4113039360" ;;
esac'
stub blkid 'echo part-uuid'
stub findfs '[ "$1" = UUID=part-uuid ] && echo /dev/fake0p3'
stub swapon '
case $1 in
    --show=NAME) awk "{ print \$1 }" "$FX/active" ;;
    --show=NAME,PRIO) cat "$FX/active" ;;
    -p) echo "swapon $*" >>"$FX/calls"; echo "$3 $2" >>"$FX/active" ;;
    *) exit 64 ;;
esac'
stub swapoff '
echo "swapoff $1" >>"$FX/calls"
[ ! -e "$FX/swapoff_fails" ] || [ "$(cat "$FX/swapoff_fails")" != "$1" ] || exit 255
grep -q "^$1 " "$FX/active" || exit 255
grep -v "^$1 " "$FX/active" >"$FX/active.new"
mv "$FX/active.new" "$FX/active"'
stub fallocate '
echo "fallocate $*" >>"$FX/calls"
if [ -e "$FX/fallocate_fails" ]; then truncate -s 1G "$3"; echo "fallocate: No space left on device" >&2; exit 1; fi
truncate -s "$2" "$3"'
stub mkswap 'echo "mkswap $*" >>"$FX/calls"'
stub df 'echo header; echo "/dev/fake0p2 0 0 $(cat "$FX/free") 0% /"'
stub findmnt 'case $* in *UUID*) echo root-uuid ;; *) echo /dev/fake0p2 ;; esac'
stub filefrag 'printf " ext:     logical_offset:        physical_offset: length:\n   0:        0..   32767:      34816..     67583:  32768:\n"'
# $FX/<name>_fails: fail once per file; $FX/<name>_kill: the run is interrupted during the update
for u in update-initramfs update-grub; do
    stub "$u" 'me=${0##*/}
echo "$me" >>"$FX/calls"
if [ -e "$FX/${me}_kill" ]; then rm "$FX/${me}_kill"; kill -KILL "$PPID"; fi
[ ! -e "$FX/${me}_fails" ] || { rm "$FX/${me}_fails"; exit 1; }'
done

other_lines='# swap was on /dev/fake0p3
UUID=root-uuid /               ext4    errors=remount-ro 0       1'

# fixture: the MacBook before this change, resuming from its 7.9 GB partition
fixture() {
    rm -rf "$FX"
    mkdir -p "$FX/etc/initramfs-tools/conf.d" "$FX/power"
    echo "MemTotal:        8033816 kB" >"$FX/meminfo"
    printf '%s\nUUID=part-uuid none            swap    sw              0       0\n' "$other_lines" >"$FX/etc/fstab"
    echo "RESUME=UUID=part-uuid" >"$FX/etc/initramfs-tools/conf.d/resume"
    echo 8487174144 >"$FX/partsize"
    echo 700000 >"$FX/free"
    printf '/dev/zram0 100\n/dev/fake0p3 -1\n' >"$FX/active"
    : >"$FX/calls"
}

run() { # sets rc and $FX/out
    rc=0
    # the braces keep bash's "Killed" notice of the interrupted runs out of the report
    { PATH="$tmp/bin:$PATH" bash "$tmp/hibernate.sh" >"$FX/out" 2>&1; } 2>/dev/null || rc=$?
}
fail() {
    echo "not ok  $case_name: $1" >&2
    failures=$((failures + 1))
}
ok_run() { [ "$rc" = 0 ] || fail "exit $rc: $(cat "$FX/out")"; }
size() { stat -c %s "$FX/swapfile"; }
line() { grep -qxF "$1" "$2" || fail "$2 lacks [$1]: $(cat "$2")"; }
prio() { grep -qxF "$1 $2" "$FX/active" || fail "$1 is not at priority $2: $(tr '\n' ' ' <"$FX/active")"; }
full=$((24576 * 1048576))
done_case() { [ "$failures" != "$before" ] || echo "ok      $case_name"; }
begin() {
    case_name=$1
    before=$failures
    fixture
}

begin "upgrade from a small partition: file of RAM + 16 GB, partition before it, RESUME=none"
run
ok_run
[ "$(size)" = "$full" ] || fail "size $(size)"
prio "$FX/swapfile" 1
prio /dev/fake0p3 5
prio /dev/zram0 100
line "UUID=part-uuid none swap sw,pri=5 0 0" "$FX/etc/fstab"
line "$FX/swapfile none swap sw,pri=1 0 0" "$FX/etc/fstab"
[ "$(head -n 2 "$FX/etc/fstab")" = "$other_lines" ] || fail "other fstab lines changed: $(cat "$FX/etc/fstab")"
line "RESUME=none" "$FX/etc/initramfs-tools/conf.d/resume"
grep -q "resume=UUID=root-uuid resume_offset=34816" "$FX/etc/default/grub.d/hibernate.cfg" || fail "grub.d is wrong"
line CHANGED "$FX/out"
done_case

case_name="a second run changes nothing"
before=$failures
cp "$FX/etc/fstab" "$FX/fstab.was"
: >"$FX/calls"
run
ok_run
! grep -qx CHANGED "$FX/out" || fail "printed CHANGED"
[ ! -s "$FX/calls" ] || fail "ran: $(cat "$FX/calls")"
cmp -s "$FX/fstab.was" "$FX/etc/fstab" || fail "fstab changed"
done_case

# an older setup's smaller file, active at pri=10
small_file() {
    truncate -s 9893M "$FX/swapfile"
    echo "$FX/swapfile none swap sw,pri=10 0 0" >>"$FX/etc/fstab"
    echo "$FX/swapfile 10" >>"$FX/active"
}

begin "a smaller file is replaced"
small_file
run
ok_run
[ "$(size)" = "$full" ] || fail "size $(size)"
prio "$FX/swapfile" 1
[ "$(grep -c "^$FX/swapfile " "$FX/etc/fstab")" = 1 ] || fail "fstab: $(cat "$FX/etc/fstab")"
line "$FX/swapfile none swap sw,pri=1 0 0" "$FX/etc/fstab"
done_case

begin "a big enough file keeps its place and gets pri=1"
small_file
truncate -s 24576M "$FX/swapfile"
run
ok_run
! grep -q fallocate "$FX/calls" || fail "recreated the file"
prio "$FX/swapfile" 1
line "$FX/swapfile none swap sw,pri=1 0 0" "$FX/etc/fstab"
done_case

begin "swapoff of a file to replace fails: stops, the file and fstab stay"
small_file
echo "$FX/swapfile" >"$FX/swapoff_fails"
cp "$FX/etc/fstab" "$FX/fstab.was"
run
[ "$rc" != 0 ] || fail "exit 0"
[ "$(size)" = $((9893 * 1048576)) ] || fail "the file was touched"
cmp -s "$FX/fstab.was" "$FX/etc/fstab" || fail "fstab changed"
done_case

begin "fallocate fails midway: no short file is left, and the next run succeeds"
: >"$FX/fallocate_fails"
run
[ "$rc" != 0 ] || fail "exit 0"
[ ! -e "$FX/swapfile" ] && [ ! -e "$FX/swapfile.new" ] || fail "a file is left"
line "RESUME=UUID=part-uuid" "$FX/etc/initramfs-tools/conf.d/resume"
rm "$FX/fallocate_fails"
run
ok_run
[ "$(size)" = "$full" ] || fail "size $(size)"
done_case

begin "not enough disk: says so and changes nothing"
small_file
echo 10000 >"$FX/free"
cp "$FX/etc/fstab" "$FX/fstab.was"
run
[ "$rc" != 0 ] || fail "exit 0"
grep -q 'not enough disk space' "$FX/out" || fail "message: $(cat "$FX/out")"
[ ! -s "$FX/calls" ] || fail "ran: $(cat "$FX/calls")"
cmp -s "$FX/fstab.was" "$FX/etc/fstab" || fail "fstab changed"
done_case

begin "the partition's swapoff fails: stays on, says the priority applies at the next boot"
echo /dev/fake0p3 >"$FX/swapoff_fails"
run
ok_run
prio /dev/fake0p3 -1
line "UUID=part-uuid none swap sw,pri=5 0 0" "$FX/etc/fstab"
grep -q 'until the next boot' "$FX/out" || fail "message: $(cat "$FX/out")"
done_case

begin "a partition of RAM + 16 GB: resumes from it, an old file is retired"
small_file
echo $((24 * 1073741824)) >"$FX/partsize"
run
ok_run
[ ! -e "$FX/swapfile" ] || fail "the file is left"
! grep -q "^$FX/swapfile " "$FX/etc/fstab" || fail "fstab still has the file"
line "RESUME=UUID=part-uuid" "$FX/etc/initramfs-tools/conf.d/resume"
[ ! -e "$FX/etc/default/grub.d/hibernate.cfg" ] || fail "grub.d is left"
done_case

begin "a big partition and an old file whose swapoff fails: stops"
small_file
echo $((24 * 1073741824)) >"$FX/partsize"
echo "$FX/swapfile" >"$FX/swapoff_fails"
run
[ "$rc" != 0 ] || fail "exit 0"
[ -e "$FX/swapfile" ] || fail "the file in use was deleted"
done_case

# The update fails (or the run is killed during it): the next run must redo it, the one after must not.
kernel_untouched() { [ ! -e "$FX/power/resume" ] && [ ! -e "$FX/power/resume_offset" ] || fail "/sys/power was written"; }
for update in update-initramfs update-grub; do
    for how in fails kill; do
        for branch in file partition; do
            begin "$update $how ($branch): redone by the next run, then left alone"
            if [ "$branch" = partition ]; then
                # an older setup resuming from a file, so both configs change
                small_file
                echo $((24 * 1073741824)) >"$FX/partsize"
                echo "RESUME=none" >"$FX/etc/initramfs-tools/conf.d/resume"
                mkdir -p "$FX/etc/default/grub.d"
                echo old >"$FX/etc/default/grub.d/hibernate.cfg"
            fi
            : >"$FX/${update}_$how"
            run
            [ "$rc" != 0 ] || fail "exit 0"
            kernel_untouched
            : >"$FX/calls"
            run
            ok_run
            grep -qx "$update" "$FX/calls" || fail "$update not run again: $(cat "$FX/calls")"
            line CHANGED "$FX/out"
            [ -e "$FX/power/resume" ] || fail "/sys/power/resume not written"
            : >"$FX/calls"
            run
            ok_run
            [ ! -s "$FX/calls" ] || fail "third run ran: $(cat "$FX/calls")"
            ! grep -qx CHANGED "$FX/out" || fail "third run printed CHANGED"
            done_case
        done
    done
done

begin "disk: exactly 5 GB left free is enough"
echo $((24576 + 5120)) >"$FX/free"
run
ok_run
[ "$(size)" = "$full" ] || fail "no file"
done_case

begin "disk: 1 MB less than that is refused"
echo $((24576 + 5119)) >"$FX/free"
run
[ "$rc" != 0 ] || fail "exit 0"
grep -q '5120 MB must stay free' "$FX/out" || fail "message: $(cat "$FX/out")"
[ ! -e "$FX/swapfile" ] || fail "a file was made"
done_case

begin "disk: the file being replaced counts as free"
small_file
echo $((24576 + 5120 - 9893)) >"$FX/free"
run
ok_run
[ "$(size)" = "$full" ] || fail "size $(size)"
done_case

[ "$failures" -eq 0 ] || exit 1
