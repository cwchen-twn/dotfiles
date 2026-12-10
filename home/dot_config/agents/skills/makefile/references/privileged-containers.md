# Privileged containers for loop-device e2e suites

For `test/e2e/docker`-style targets whose tests need loop devices (udisks, mkfs, mdadm): the suite runs in a
`docker run --privileged` container. Two traps, learned in cwchen-twn/catopia-disk#7. The worked example is
catopia-disk's `scripts/e2e-container.sh` (cwchen-twn/catopia-disk#7), the setup near the top of its body.

## 1. The container's `/dev` is a snapshot

- `/dev` is filled when the container starts. A loop node created later is missing, and udisks fails with
  `Failed to open the /dev/loop0 device`.
- Fix: `mount -t devtmpfs devtmpfs /dev`, before udevd, D-Bus or any loop work.

## 2. That mount hides what the container had

Remake it right after the devtmpfs mount, in this order:

1. `mkdir -p /dev/pts /dev/shm`, then `mount -t devpts -o gid=5,mode=620,ptmxmode=666 devpts /dev/pts` and
   `mount -t tmpfs tmpfs /dev/shm`, then `ln -sf pts/ptmx /dev/ptmx`. Without them pty tests fail with
   `open /dev/ptmx: no such device`.
2. `ln -sfn /proc/self/fd /dev/fd`, plus `/dev/stdin`, `/dev/stdout`, `/dev/stderr` linked to `/proc/self/fd/0`,
   `/1`, `/2`. Without `/dev/fd`, bash process substitution (`<(cmd)`) silently reads nothing.
3. Self-check before anything depends on it: `[ -e /dev/fd/0 ] && cat <(echo ok)`, and exit non-zero if it fails.

## 3. PATH

- Debian keeps `mkfs.*`, `losetup` and `mdadm` in `/usr/sbin`, which a non-login PATH lacks. Pass
  `-e PATH=…:/usr/local/sbin:/usr/sbin:/sbin:…` to `docker run` and set it in any harness script.

## 4. Fixtures

- The target follows the contract's rule: tests write fixtures to a scratch dir unless `update=1` is given (the example
  passes `-e <VAR>=/src/testdata/fixtures` only `$(if $(update),…)`).
