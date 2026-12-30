#!/bin/sh
# partman/early_command (busybox, inside the installer): install to the first disk that is not the USB stick we
# booted from, and wipe its old partition tables so a used drive (APFS, old GPT, LVM...) can't trigger prompts.
# Usage: pick-disk.sh RELEASE. Refuses, with the disks untouched, when the installer is not RELEASE's.
set -u

# The testing image moves on to the next release once this one is stable, and an installer sets the target to its own
# release: it would wipe the disk and install the wrong one. Exit 1 alone only shows an error that Enter dismisses, and
# partman goes on. So its step that opens the disks fails from now on, which sends it back to the menu on every try. It
# has to be a step that exists: partman lists them before it runs this script.
release=$1
if ! grep -qi "\"$release\"" /cdrom/.disk/info; then
    logger -t pick-disk "refused: the profile is for $release, the installer is $(cat /cdrom/.disk/info)"
    printf '#!/bin/sh\nexit 1\n' >/usr/lib/partman/init.d/30parted
    exit 1
fi

src=$(awk '$2 == "/cdrom" { print $1 }' /proc/mounts | head -n 1)
src=${src#/dev/}
if [ -n "$src" ] && [ -e "/sys/class/block/$src/partition" ]; then
    src=$(basename "$(dirname "$(readlink -f "/sys/class/block/$src")")")
fi

disk=
for d in $(list-devices disk); do
    [ "${d#/dev/}" = "$src" ] && continue
    disk=$d
    break
done

if [ -z "$disk" ]; then
    logger -t pick-disk "no internal disk found (boot media: $src); partman will ask"
    exit 0
fi
logger -t pick-disk "installing to $disk (boot media: $src)"

# Zero the primary and the backup GPT so partman sees a blank disk (a half-wiped GPT makes parted prompt).
name=${disk#/dev/}
sectors=$(cat "/sys/class/block/$name/size")
dd if=/dev/zero of="$disk" bs=1M count=16 2>/dev/null
dd if=/dev/zero of="$disk" bs=512 seek=$((sectors - 2048)) count=2048 2>/dev/null
sync

debconf-set partman-auto/disk "$disk"
debconf-set grub-installer/bootdev "$disk"
