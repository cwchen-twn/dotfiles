"""mem-stat against a fake /proc, /sys and /tmp (make test/mem-stat; python3 -I scripts/test_mem_stat.py).

scripts/fixtures/mem-stat/ holds real captures of the 8 GB MacBook (host name and the killed process's command line
trimmed). What no capture exists for is transformed from one and marked "stand-in": a swapoff gap, the pagemap bytes
(the kernel hides the swap type without root; its numbers are those of the root probe, probe-swaptype.out).
"""

import collections
import contextlib
import importlib.machinery
import importlib.util
import io
import json
import os
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from array import array
from unittest import mock

ROOT = pathlib.Path(__file__).resolve().parent.parent
HELPER = ROOT / "home/dot_local/bin/executable_mem-stat-report"
FUNCTION = ROOT / "home/dot_config/fish/functions/mem-stat.fish"
FIX = ROOT / "scripts/fixtures/mem-stat"
PAGE = os.sysconf("SC_PAGE_SIZE")


def load():
    loader = importlib.machinery.SourceFileLoader("mem_stat", str(HELPER))
    module = importlib.util.module_from_spec(importlib.util.spec_from_loader("mem_stat", loader))
    loader.exec_module(module)
    return module


def fixture(name):
    return (FIX / name).read_text()


BANNER, KILLED = fixture("journal-banner.log"), fixture("journal-kill.log")
SWAPS = fixture("swaps")
FsStat = collections.namedtuple("FsStat", "f_blocks f_bfree f_frsize")


def probe():
    """The root probe's findings: {type: (pages, highest offset)}."""
    out = {}
    pattern = r"type (\d+): (\d+) pages = \d+ MB, highest offset (\d+)"
    for t, pages, offset in re.findall(pattern, fixture("probe-swaptype.out")):
        out[int(t)] = (int(pages), int(offset))
    assert len(out) == 3, out
    return out


class Machine(unittest.TestCase):
    """A fake root built from the captures; each test removes or changes what it is about."""

    def setUp(self):
        self.mem = load()
        self.root = pathlib.Path(tempfile.mkdtemp(prefix="mem-stat-test-"))
        self.addCleanup(shutil.rmtree, self.root)
        self.mem.ROOT = self.root
        for target, name in {
            "proc/swaps": "swaps",
            "proc/meminfo": "meminfo",
            "proc/pressure/memory": "pressure",
            "proc/self/mountinfo": "mountinfo",
            "sys/block/zram0/mm_stat": "mm_stat",
            "sys/power/resume": "resume",
            "sys/power/resume_offset": "resume_offset",
        }.items():
            self.write(target, fixture(name))
        self.write("var/log/journal/0/system.journal", "")
        self.process(1146, "earlyoom", cmdline=fixture("earlyoom.cmdline"))
        self.process(100, "conky")
        (self.root / "tmp").mkdir()
        self.devnums = {("/swapfile", "st_dev"): "259:2"}
        self.mem.devnum = lambda p, field: self.devnums.get((p, field))
        self.mem.statvfs = lambda p: FsStat(1000000, 700000, 4096)
        self.journal_lines = []  # what journalctl prints for --since today
        self.banner_lines = BANNER.splitlines()
        self.journal_status = 0
        self.sudo = None  # (returncode, stdout)
        self.commands = []
        patcher = mock.patch.object(subprocess, "run", self.run_command)
        patcher.start()
        self.addCleanup(patcher.stop)

    def run_command(self, cmd, **kwargs):
        self.commands.append(cmd)
        if cmd[0] == "journalctl":
            lines = self.banner_lines if "-b" in cmd else self.journal_lines
            return subprocess.CompletedProcess(cmd, self.journal_status, "".join(f"{x}\n" for x in lines), "")
        assert cmd[:4] == ["sudo", "/usr/bin/python3", "-I", "-c"] and cmd[4] == self.mem.ROOT_CODE, cmd
        return subprocess.CompletedProcess(cmd, self.sudo[0], self.sudo[1])

    def write(self, target, text):
        file = self.root / target
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_text(text)

    def process(self, pid, name, cmdline="", status=None, rollup=None):
        self.write(f"proc/{pid}/comm", name + "\n")
        self.write(f"proc/{pid}/status", fixture("status") if status is None else status)
        self.write(f"proc/{pid}/smaps_rollup", fixture("smaps_rollup") if rollup is None else rollup)
        self.write(f"proc/{pid}/cmdline", cmdline)

    def call(self, *args):
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            code = self.mem.main(list(args))
        return code, out.getvalue(), err.getvalue()

    def output(self, *args):
        code, out, err = self.call(*args)
        self.assertEqual(code, 0, err)
        return out


class Overview(Machine):
    def test_devices_and_roles(self):
        out = self.output()
        self.assertIn("Swapped shared memory and /tmp files are in no app's figure", out)
        self.assertRegex(out, r"zram +3\.8 GB of 3\.8 GB +priority 100 +/dev/zram0\n +compressed swap in RAM")
        self.assertIn("compressed swap in RAM, used first", out)
        self.assertRegex(out, r"takes 1\.\d GB of RAM, compressing 3\.0x")
        self.assertRegex(out, r"partition .* priority 5 +/dev/nvme0n1p3\n +swap on disk, swap only once zram is full")
        self.assertRegex(
            out,
            r"swapfile +0 MB of 24\.0 GB +priority 1 +/swapfile\n"
            r" +hibernation image first, swap only once zram and the partition are full\n",
        )

    def test_hibernation_needs_resume_to_name_the_device(self):
        for resume, offset in (("0:0", "236322816"), ("259:9", "236322816"), ("259:2", "0")):
            self.write("sys/power/resume", resume)
            self.write("sys/power/resume_offset", offset)
            out = self.output()
            self.assertNotIn("hibernation", out, (resume, offset))
            self.assertIn("swap on disk, swap only once zram and the partition are full", out)

    def test_hibernation_on_a_partition(self):
        self.devnums[("/dev/nvme0n1p3", "st_rdev")] = "259:3"
        self.write("sys/power/resume", "259:3\n")
        self.write("sys/power/resume_offset", "0\n")
        self.assertIn("hibernation image first, swap only once zram is full", self.output())

    def test_two_zram_devices(self):
        extra = next(line for line in SWAPS.splitlines() if "zram0" in line).replace("zram0", "zram1")
        self.write("proc/swaps", SWAPS + extra + "\n")  # stand-in
        self.write("sys/block/zram1/mm_stat", fixture("mm_stat"))
        out = self.output()
        self.assertIn("zram zram0", out)
        self.assertIn("used together with zram zram", out)
        self.assertEqual(out.count("of RAM, compressing"), 2)

    def test_apps_count_proportionally_and_fall_back(self):
        self.process(101, "conky")
        self.process(102, "other")
        (self.root / "proc/102/smaps_rollup").unlink()
        (self.root / "proc/102/smaps_rollup").mkdir()  # unreadable, even to root (the CI job)
        kernel = "".join(x for x in fixture("status").splitlines(True) if not x.startswith("Vm"))  # a kernel thread
        self.process(2, "kthreadd", status=kernel)
        out = self.output()
        pss = self.mem.kb_field(fixture("smaps_rollup"), "Pss")
        swap = self.mem.kb_field(fixture("smaps_rollup"), "SwapPss")
        self.assertRegex(out, rf"conky +{self.mem.size(2 * pss)} +{self.mem.size(2 * swap)} +2\n")
        self.assertRegex(out, r"other +3 MB +14 MB +1\n")  # VmRSS and VmSwap of the captured status
        self.assertIn("Except 1 of 4 processes this user can't read", out)
        self.assertNotIn("kthreadd", out)

    def test_top_n_and_sorting(self):
        self.process(101, "big", rollup=re.sub(r"(?m)^Pss: +\d+", "Pss: 900000", fixture("smaps_rollup")))
        out = self.output("1")
        self.assertIn("Top 1 apps", out)
        self.assertRegex(out, r"Top 1 apps.*\n  big ")
        self.assertNotRegex(out, r"(?m)^  conky ")

    def test_swap_column_labels(self):
        self.assertRegex(self.output(), r"RAM +swap, unsplit +processes")
        self.assertIn("mem-stat --where splits it", self.output())
        self.write("proc/swaps", re.sub(r"(nvme0n1p3\s+partition\s+\d+\s+)\d+", r"\g<1>0", SWAPS))
        out = self.output()
        self.assertRegex(out, r"RAM +swap \(zram\) +processes")
        self.assertNotIn("--where", out)

    def test_pressure_and_limits(self):
        out = self.output()
        self.assertIn("last 60 s: some tasks 0.", out)
        self.assertIn("SIGTERM below 10% RAM and 45% swap free, SIGKILL below 5% and 22%", out)

    def test_nothing_there(self):
        shutil.rmtree(self.root / "sys")
        shutil.rmtree(self.root / "proc/1146")
        (self.root / "proc/pressure/memory").unlink()
        self.write("proc/swaps", SWAPS.splitlines(True)[0])
        mounts = fixture("mountinfo").splitlines(True)
        self.write("proc/self/mountinfo", "".join(x for x in mounts if " /tmp " not in x))
        out = self.output()
        self.assertIn("Swap\n  none\n", out)
        self.assertIn("/tmp is on disk", out)
        self.assertIn("earlyoom   not running", out)
        self.assertIn("Pressure   not available", out)
        self.assertNotIn("Swapped /tmp", out)
        self.assertRegex(out, r"RAM +swap +processes")
        self.assertEqual(self.output("--where"), "No swap: nothing to split.\n")
        self.assertFalse([c for c in self.commands if c[0] == "sudo"])

    def test_untrusted_names_are_printed_clean(self):
        self.process(101, "a) (b\n\x1b[2J")
        (self.root / "tmp/x\x1b[31m\ny").mkdir()
        (self.root / "tmp/x\x1b[31m\ny/f").write_bytes(b"x" * 2_000_000)
        self.journal_lines = ['host earlyoom[1]: sending SIGTERM to process 9 uid 1 "\x1b]0;evil\x07"']
        out = self.output()
        self.assertIn("a) (b??[2J", out)
        self.assertIn("x?[31m?y/", out)
        self.assertNotIn("\x1b", out)
        self.assertNotIn("\x07", out)


class Tmp(Machine):
    def fill(self, name, size):
        folder = self.root / "tmp" / name
        folder.mkdir()
        (folder / "f").write_bytes(b"x" * size)
        return folder

    def test_use_limit_and_largest_folders(self):
        self.fill("small", 2_000_000)
        big = self.fill("big", 8_000_000)
        os.link(big / "f", big / "again")  # a hard link counts once
        self.fill("tiny", 10)
        (self.root / "tmp/link").symlink_to(big)
        out = self.output()
        self.assertIn("/tmp (tmpfs: RAM and swap)  1.1 GB of 3.8 GB", out)
        self.assertRegex(out, r" 8 MB  big/\n +2 MB  small/\n")
        self.assertNotIn("tiny/", out)
        self.assertNotIn("link/", out)

    def test_other_filesystems_are_not_entered(self):
        big = self.fill("big", 8_000_000)
        self.assertEqual(self.mem.folder_size(str(big), os.stat(big).st_dev + 1), (0, False))

    def test_unreadable_folders_are_noted(self):
        shown, hidden = self.fill("shown", 2_000_000), self.fill("hidden", 10)
        (shown / "no").mkdir()
        (hidden / "no").mkdir()
        scandir = os.scandir

        def refuse(p):
            if str(p).endswith("/no"):
                raise PermissionError(13, "Permission denied")
            return scandir(p)

        with mock.patch.object(os, "scandir", refuse):
            out = self.output()
        self.assertIn("shown/  (partly unreadable)", out)
        self.assertIn("1 more folder(s) could not be read in full", out)


class Earlyoom(Machine):
    def test_only_real_kills_count(self):
        self.journal_lines = BANNER.splitlines()
        self.assertIn("no kills today", self.output())
        self.journal_lines = (BANNER + KILLED).splitlines()
        out = self.output()
        self.assertIn("killed 1 process(es) today; last: Dec 21 16:49:53", out)
        self.assertIn('"brave"', out)

    def test_the_old_pattern_counts_the_banner(self):
        self.journal_lines = (BANNER + KILLED).splitlines()
        self.mem.KILL = "sending SIG"
        self.assertIn("killed 2 process(es)", self.output())

    def test_an_unreadable_journal_is_not_no_kills(self):
        self.journal_status = 1
        self.assertIn("kills today unknown", self.output())
        self.journal_status = 0
        shutil.rmtree(self.root / "var")  # journalctl exits 0 with nothing for a user outside the journal's groups
        out = self.output()
        self.assertIn("kills today unknown", out)
        self.assertNotIn("no kills", out)

    def test_arguments(self):
        real = fixture("earlyoom.cmdline").split("\0")[1:-1]
        for argv, limits in (
            (real, (10, 5, 45, 22)),
            ([], (10, 5, 10, 5)),
            (["-s45,22", "-m", "20"], (20, 10, 45, 22)),
            (["-s", "45"], (10, 5, 45, 22.5)),
            (["-ps45"], (10, 5, 45, 22.5)),
            (["--avoid=-s", "-r0"], (10, 5, 10, 5)),
            (["-M", "1000"], None),
            (["-S100000"], None),
            (["-s"], None),
            (["-s", "x"], None),
            (["--unknown"], None),
            (["-Z"], None),
            (["stray"], None),
        ):
            self.assertEqual(self.mem.limits_from_args(argv), limits, argv)

    def test_limits_fall_back_to_the_banner(self):
        self.write("proc/1146/cmdline", "/usr/bin/earlyoom\0-S\x00100000\0")
        self.assertIn("SIGTERM below 10% RAM and 45% swap free, SIGKILL below 5% and 22%", self.output())
        cmd = ["journalctl", "-u", "earlyoom", "--no-pager", "-q", "-b", "-o", "cat", "_PID=1146"]
        self.assertIn(cmd, self.commands)
        self.banner_lines = []
        self.assertIn("running, but its limits can't be read", self.output())


class Where(Machine):
    def devices(self, text=SWAPS):
        self.write("proc/swaps", text)
        return self.mem.swaps()

    def seen(self):
        return {t: v for t, v in probe().items() if t < self.mem.FIRST_MARKER_TYPE}

    def test_the_real_capture_maps(self):
        devs = self.devices(fixture("probe-swaptype.out").split("\nline sizes")[0].split("\n", 1)[1] + "\n")
        self.assertEqual(self.mem.map_types(devs, self.seen()), {1: 1, 2: 2})

    def test_a_gap_left_by_swapoff(self):  # stand-in: the swapfile's line removed, types 1 and 2 keep their numbers
        devs = self.devices("".join(x for x in SWAPS.splitlines(True) if not x.startswith("/swapfile")))
        self.assertEqual(self.mem.map_types(devs, self.seen()), {1: 0, 2: 1})

    def test_it_does_not_guess(self):
        devs = self.devices()
        self.assertIsNone(self.mem.map_types(devs, {2: (10, 100)}))  # zram or the partition
        self.assertIsNone(self.mem.map_types(devs, {1: (10, devs[1].size_kb * 1024 // PAGE + 10**7)}))  # fits nothing
        self.assertIsNone(self.mem.map_types(devs, {0: (10, 1)}))  # the swapfile is unused
        self.assertEqual(self.mem.map_types(devs, {}), {})

    def root_says(self, seen, pid="100"):
        types = {str(t): list(v) for t, v in seen.items()}
        self.sudo = (0, json.dumps({"pids": {pid: types, "99999": types}, "denied": 0}).encode())

    def test_split_per_app_without_the_markers(self):
        self.root_says(probe())
        out = self.output("--where", "3")
        self.assertRegex(out, r"Top 3 apps +RAM +zram +partition +swapfile +processes")
        zram, partition = (self.mem.size(probe()[t][0] * PAGE // 1024) for t in (1, 2))
        self.assertRegex(out, rf"conky +\d+ MB +{zram} +{partition} +0 MB +1\n")
        self.assertIn("apps don't add up", out)

    def test_ambiguous_types_print_unsplit(self):
        self.root_says({2: (256, 100)})
        out = self.output("--where")
        self.assertIn("can't be told apart", out)
        self.assertRegex(out, r"swap, unsplit")

    def test_refused_sudo(self):
        self.sudo = (1, b"")
        code, out, err = self.call("--where")
        self.assertEqual((code, out), (1, ""))
        self.assertIn("sudo failed or was refused", err)

    def test_root_code_reads_pagemap(self):
        """The code sudo runs, on a fake /proc: smaps as captured (addresses moved down), pagemap bytes a stand-in."""
        proc = self.root / "proc"
        smaps = fixture("smaps").replace("4191c", "0000")
        swapped = 1 << 62
        first, clean, last = (int(a, 16) // PAGE for a in re.findall(r"(?m)^([0-9a-f]+)-", smaps))
        # a mapped file's name with a \r in it (the kernel escapes only \n) forges no range and no Swap line
        header = re.search(rf"(?m)^0*{clean * PAGE:x}-.*$", smaps)[0]
        forged = f"{header} /x\r{header.split()[0]} \rSwap: 9 kB"
        self.write("proc/100/smaps", smaps.replace(header, forged))
        with open(proc / "100/pagemap", "wb") as f:
            for page, entries in (
                (first, [swapped | 1 | 500 << 5, swapped | 2 | 7 << 5, 1 << 63]),
                (clean, [swapped | 1 | 900 << 5]),  # smaps says this mapping holds no swap: never read
                (last, [swapped | 1 | 400 << 5, swapped | 31 | 4 << 5]),
            ):
                f.seek(page * 8)
                f.write(array("Q", entries).tobytes())
        self.write("proc/102/status", fixture("status").replace("VmSwap:\t   14248", "VmSwap:\t       0"))
        code = self.mem.ROOT_CODE.replace('"/proc/[0-9]*"', repr(f"{proc}/[0-9]*"))
        self.assertNotEqual(code, self.mem.ROOT_CODE)
        mock.patch.stopall()  # the real subprocess.run again
        result = subprocess.run([sys.executable, "-I", "-c", code], capture_output=True, text=True, check=True)
        data = json.loads(result.stdout)
        self.assertEqual(data["pids"]["100"], {"1": [2, 500], "2": [1, 7], "31": [1, 4]})
        self.assertNotIn("102", data["pids"])


class Arguments(Machine):
    def test_usage(self):
        for args in (["x"], ["-1"], ["5", "6"], ["--where", "x"], ["5", "--where"], ["--help"], [""]):
            code, out, err = self.call(*args)
            self.assertEqual((code, out), (2, ""), args)
            self.assertIn("usage: mem-stat [N] | mem-stat --where [N]", err)

    def fish(self, helper, *args):
        home = self.root / "home"
        target = home / ".local/bin/mem-stat-report"
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(helper)
        script = f"source {FUNCTION}; mem-stat $argv"
        env = {"HOME": str(home), "PATH": os.environ["PATH"], "XDG_CONFIG_HOME": str(home)}
        env |= {"XDG_DATA_HOME": str(home), "XDG_CACHE_HOME": str(home), "XDG_STATE_HOME": str(home)}
        mock.patch.stopall()
        cmd = ["fish", "--no-config", "-c", script, "--", *args]
        return subprocess.run(cmd, capture_output=True, text=True, env=env)

    def test_the_fish_function_passes_arguments_and_status(self):
        result = self.fish("import sys\nprint(sys.argv[1:])\nsys.exit(7)\n", "--where", "a b")
        self.assertEqual((result.returncode, result.stdout), (7, "['--where', 'a b']\n"), result.stderr)

    def test_the_fish_function_with_a_bad_argument(self):
        result = self.fish(HELPER.read_text(), "bogus")
        self.assertEqual(result.returncode, 2, result.stderr)
        self.assertIn("usage: mem-stat", result.stderr)


if __name__ == "__main__":
    unittest.main()
