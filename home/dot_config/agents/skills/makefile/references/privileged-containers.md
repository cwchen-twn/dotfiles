# Privileged containers for loop-device e2e suites

For `test/e2e/docker`-style targets whose tests need loop devices (udisks, mkfs, mdadm): the suite runs in a
`docker run --privileged` container. The traps below were learned in cwchen-twn/catopia-disk#7; its
`scripts/e2e-container.sh` is the worked example, with the `/dev/ptmx` fix of section 2 still to apply there.

## 1. The container's `/dev` is a snapshot

- `/dev` is filled when the container starts. A loop node created later is missing, and udisks fails with
  `Failed to open the /dev/loop0 device`.
- Fix: `mount -t devtmpfs devtmpfs /dev`, before udevd, D-Bus or any loop work.
- **That `/dev` is the host's.** The kernel has one devtmpfs instance, so every file the container creates, removes
  or replaces under `/dev` changes the host's `/dev`. Never `ln -sf`, `rm` or `mknod` over an existing entry there.
  Mounts are the exception: a mount made in the container stays in its mount namespace.

## 2. That mount hides what the container had

Remake it right after the devtmpfs mount, in this order:

1. `mount -t devpts -o newinstance,gid=5,mode=620,ptmxmode=666 devpts /dev/pts`, `mount -t tmpfs tmpfs /dev/shm`,
   then `mount --bind /dev/pts/ptmx /dev/ptmx`. Without them pty tests fail with `open /dev/ptmx: no such device`.
   **Never `ln -sf pts/ptmx /dev/ptmx`**: it replaces the host's `/dev/ptmx` with a symlink to the host's
   `/dev/pts/ptmx`, which systemd mounts with `ptmxmode=000`, and no user on the host can open a new terminal ("out
   of pty devices") until the node is recreated or the host reboots. Probed: the bind mount gives the container a
   working pty and leaves the host's `/dev/ptmx` inode unchanged.
2. `/dev/fd` and `/dev/stdin`, `/dev/stdout`, `/dev/stderr`, linked to `/proc/self/fd` and `/proc/self/fd/0`, `/1`,
   `/2`, created only where missing (`[ -e /dev/fd ] || ln -s /proc/self/fd /dev/fd`): a systemd host already has
   them. Without `/dev/fd`, bash process substitution (`<(cmd)`) silently reads nothing.
3. Self-check before anything depends on it: `[ -e /dev/fd/0 ] && cat <(echo ok)` and a pty (`script -qc true
   /dev/null`), and exit non-zero if either fails.

## 3. PATH

- Debian keeps `mkfs.*`, `losetup` and `mdadm` in `/usr/sbin`, which a non-login PATH lacks. Pass
  `-e PATH=…:/usr/local/sbin:/usr/sbin:/sbin:…` to `docker run` and set it in any harness script.

## 4. Fixtures

- The target follows the contract's rule: tests write fixtures to a scratch dir unless `update=1` is given (the example
  passes `-e <VAR>=/src/testdata/fixtures` only `$(if $(update),…)`).

## Review checklist (moved from `rules/shell.md`)

- **Code that runs privileged or shares a host namespace or mount** (a `--privileged` test container,
  `--network host`, `--pid host`, a bind-mounted host path): the review asks what it creates, removes or replaces
  on the host. A devtmpfs `/dev` there is the host's, as are `/sys`, loop devices and uevents. Prefer a mount over a
  file write. Example: the makefile skill's
  `references/privileged-containers.md`, where `ln -sf pts/ptmx /dev/ptmx` broke every new pty on the host.
