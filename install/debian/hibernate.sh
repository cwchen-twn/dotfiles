#!/usr/bin/env bash
# Make hibernation work on Debian/Ubuntu (initramfs-tools + GRUB). Idempotent; prints CHANGED when it changed something.
#   The image needs room next to what zram has spilled to disk, so the resume area must hold RAM + 16 GB (RAM rounded
#   up to a GiB).
#   - a swap partition that big exists: resume from it
#   - otherwise: create /swapfile at that size (pri=1) and resume from it (resume_offset). A smaller swap partition
#     listed in fstab stays as ordinary swap at pri=5, so it fills before the file and the file keeps room for the image.
#     zram keeps its pri=100.
# Standalone: curl -fsSL https://git.chenantunez.com/cwchen-twn/dotfiles/raw/branch/main/install/debian/hibernate.sh | sudo bash
# Also run by the macbook Ansible role.
set -euo pipefail
[ "$(id -u)" = 0 ] || {
    echo "run as root (sudo)" >&2
    exit 1
}

ram_mb=$(awk '/^MemTotal/ { print int($2 / 1024) }' /proc/meminfo)
changed=0

# A boot config change leaves a marker until its update command has succeeded, so a failed or interrupted update is
# run again: the file alone would look done, and the next hibernation would not be resumed.
pending=/var/lib/dotfiles-hibernate

# put FILE CONTENT MARKER: when FILE differs, leave MARKER (first) and write it.
put() {
    [ "$(cat "$1" 2>/dev/null)" != "$2" ] || return 0
    : >"$3"
    mkdir -p "$(dirname "$1")"
    printf '%s\n' "$2" >"$1"
}

# apply MARKER COMMAND...: run the update a change left pending.
apply() {
    [ -e "$1" ] || return 0
    "${@:2}"
    rm -f "$1"
    changed=1
}

swap_active() { swapon --show=NAME --noheadings | grep -x "$1" >/dev/null; }

# Never delete a swap file the kernel still uses.
swap_off_or_stop() {
    swapoff "$1" || {
        echo "swapoff $1 failed, so it stays as it is: close some programs and run this again" >&2
        exit 1
    }
}

# set_fstab_pri FIELD1 PRI: set pri= on the fstab swap line that starts with FIELD1; returns 0 if it wrote.
# Callers test it in an `if`, where set -e is off: the steps that could truncate fstab exit by themselves.
set_fstab_pri() {
    cp -p /etc/fstab /etc/fstab.new || exit 1
    awk -v spec="$1" -v want="pri=$2" '
        $1 == spec && $3 == "swap" && index("," $4 ",", "," want ",") == 0 {
            n = split($4, opt, ",")
            opts = ""
            for (i = 1; i <= n; i++) if (opt[i] !~ /^pri=/) opts = opts opt[i] ","
            $4 = opts want
        }
        { print }' /etc/fstab >/etc/fstab.new || exit 1
    if cmp -s /etc/fstab /etc/fstab.new; then
        rm -f /etc/fstab.new
        return 1
    fi
    mv /etc/fstab.new /etc/fstab || exit 1
}

# set_running_pri DEVICE PRI: the same on the running system (swapping it on if it is off).
set_running_pri() {
    local name prio now=
    while read -r name prio; do
        if [ "$(readlink -f "$name")" = "$(readlink -f "$1")" ]; then now=$prio; fi
    done < <(swapon --show=NAME,PRIO --noheadings --raw)
    [ "$now" != "$2" ] || return 0
    if [ -n "$now" ]; then
        swapoff "$1" || {
            echo "swapoff $1 failed: it keeps priority $now until the next boot" >&2
            return 0
        }
    fi
    swapon -p "$2" "$1"
    changed=1
}

# fstab_spec DEVICE: the first field of the fstab swap line for DEVICE (UUID=..., /dev/...), or nothing.
fstab_spec() {
    local spec dev
    while read -r spec; do
        case $spec in
            *=*) dev=$(findfs "$spec" 2>/dev/null) || continue ;;
            *) dev=$spec ;;
        esac
        if [ "$(readlink -f "$dev")" = "$(readlink -f "$1")" ]; then
            echo "$spec"
            return 0
        fi
    done < <(awk '$1 !~ /^#/ && $1 != "/swapfile" && $3 == "swap" { print $1 }' /etc/fstab)
}

# RAM rounded up to a GiB, so a kernel update that shifts MemTotal by some MB doesn't remake the file.
want=$(((ram_mb + 1023) / 1024 * 1024 + 16384))
swaps=$(lsblk -bnpro NAME,FSTYPE,SIZE | awk '$2 == "swap" && $1 !~ /\/zram/ { print $1, $3 }')
part=$(awk -v min=$((want * 1048576)) '$2 >= min { print $1; exit }' <<<"$swaps")
if [ -n "$part" ]; then
    uuid=$(blkid -s UUID -o value "$part")
    cmdline=
    where="swap partition $part"
    # A /swapfile from an older setup is no longer needed for resume (zram + the partition cover swap): retire it.
    if [ -f /swapfile ] || grep -qE '^/swapfile\s' /etc/fstab; then
        if swap_active /swapfile; then swap_off_or_stop /swapfile; fi
        sed -i '\|^/swapfile[[:space:]]|d' /etc/fstab
        rm -f /swapfile /swapfile.new
        changed=1
    fi
else
    # Built under a second name, so a failed or interrupted run never leaves a short /swapfile behind.
    trap 'rm -f /swapfile.new' EXIT
    rm -f /swapfile.new
    have=0
    [ ! -f /swapfile ] || have=$(($(stat -c %s /swapfile) / 1048576))
    if [ "$have" -lt "$want" ]; then
        free=$(df -Pm "$(dirname /swapfile)" | awk 'NR == 2 { print $4 }')
        [ $((free + have - want)) -ge 5120 ] || {
            echo "not enough disk space: /swapfile needs ${want} MB and 5120 MB must stay free," \
                "$((free + have)) MB are available" >&2
            exit 1
        }
        if swap_active /swapfile; then swap_off_or_stop /swapfile; fi
        sed -i '\|^/swapfile[[:space:]]|d' /etc/fstab
        rm -f /swapfile
        fallocate -l "${want}M" /swapfile.new
        chmod 600 /swapfile.new
        mkswap /swapfile.new >/dev/null
        mv /swapfile.new /swapfile
        changed=1
    fi
    if ! grep -qE '^/swapfile\s' /etc/fstab; then
        echo '/swapfile none swap sw,pri=1 0 0' >>/etc/fstab
        changed=1
    elif set_fstab_pri /swapfile 1; then
        changed=1
    fi
    set_running_pri /swapfile 1
    # The smaller partitions, after the file is on: their pages have somewhere to go.
    while read -r dev _; do
        [ -n "$dev" ] || continue
        spec=$(fstab_spec "$dev")
        if [ -z "$spec" ]; then
            echo "$dev has no swap line in /etc/fstab: its priority stays as it is" >&2
            continue
        fi
        if set_fstab_pri "$spec" 5; then changed=1; fi
        set_running_pri "$dev" 5
    done <<<"$swaps"
    uuid=$(findmnt -no UUID -T /swapfile)
    offset=$(filefrag -v /swapfile | awk '$1 == "0:" { sub(/\.\.$/, "", $4); print $4 }')
    cmdline="resume=UUID=$uuid resume_offset=$offset"
    where="/swapfile (${want} MB)"
fi

mkdir -p "$pending"
initramfs_resume=/etc/initramfs-tools/conf.d/resume
# Swap file: the initramfs takes resume=/resume_offset= from the kernel command line, which overrides conf.d. RESUME=none
# rather than no file: without a value, initramfs-tools picks the biggest swap device itself (the old partition).
if [ -z "$cmdline" ]; then resume_conf="RESUME=UUID=$uuid"; else resume_conf="RESUME=none"; fi
put "$initramfs_resume" "$resume_conf" "$pending/initramfs"
apply "$pending/initramfs" update-initramfs -u
grubcfg=/etc/default/grub.d/hibernate.cfg
if [ -n "$cmdline" ]; then
    put "$grubcfg" "GRUB_CMDLINE_LINUX_DEFAULT=\"\$GRUB_CMDLINE_LINUX_DEFAULT $cmdline\"" "$pending/grub"
elif [ -f "$grubcfg" ]; then
    : >"$pending/grub"
    rm -f "$grubcfg"
fi
apply "$pending/grub" update-grub

# Point the running kernel at it too, so hibernating works before the next reboot (offset first, then device).
# Last, so it never points where the boot config doesn't.
if [ -n "$cmdline" ]; then
    dev=$(findmnt -no SOURCE -T /swapfile)
    echo "$offset" >/sys/power/resume_offset
else
    dev=$part
    echo 0 >/sys/power/resume_offset
fi
lsblk -dno MAJ:MIN "$dev" | tr -d ' ' >/sys/power/resume

echo "hibernation resumes from $where (RAM ${ram_mb} MB)"
[ "$changed" = 0 ] || echo CHANGED
