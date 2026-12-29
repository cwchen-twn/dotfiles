"""agents-doctor against fixture repos (make test/agents-doctor; python3 -I scripts/test_agents_doctor.py).

Every fixture repo starts from scripts/fixtures/agents-doctor/, verbatim copies of the CLAUDE.md, Makefile and
renovate.json of the project-template repo (a repo that follows the standard), and gets a bare `origin`, so the
ls-remote and fetch path is the one tested. A mutation case per rule of standard.md is enforced: a rule ID without one
fails the run, naming it.
"""

import ast
import contextlib
import importlib.machinery
import importlib.util
import io
import os
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
DOCTOR = ROOT / "home/dot_local/bin/executable_agents-doctor"
AGENTS = ROOT / "home/dot_config/agents"
FIX = ROOT / "scripts/fixtures/agents-doctor"
TODAY = "2027-06-01"  # every rule is older than 30 days then
HOST = "home.test"


def load(name, path):
    spec = importlib.util.spec_from_loader(name, importlib.machinery.SourceFileLoader(name, str(path)))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


doctor = load("doctor", DOCTOR)
devflow = load("devflow", ROOT / "home/dot_local/bin/executable_devflow")
GIT = {"GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_SYSTEM": "/dev/null", "PATH": os.environ["PATH"]}
BASE = {p.name: p.read_text() for p in FIX.iterdir()}
PROFILE_MD = AGENTS / "skills/git-flow/references/profile.md"
MAKEFILE_BASE = AGENTS / "skills/makefile/templates/Makefile.base"


def git(cwd, *args):
    cmd = ["git", "-C", str(cwd), "-c", "user.name=t", "-c", "user.email=t@t", *args]
    subprocess.run(cmd, check=True, env=GIT, capture_output=True)


class Sandbox(unittest.TestCase):
    def setUp(self):
        self.tmp = pathlib.Path(tempfile.mkdtemp(prefix="agents-doctor-test-"))
        self.addCleanup(shutil.rmtree, self.tmp)
        self.repos = self.tmp / "repos"
        self.levels = self.tmp / "levels.tsv"
        self.levels.write_text("")
        self.src = dict(STANDARD=AGENTS / "standard.md", SKILLS=AGENTS / "skills", PROFILE_MD=PROFILE_MD)
        self.src["MAKEFILE_BASE"] = MAKEFILE_BASE
        (self.tmp / "rules").mkdir()

    def repo(self, name, files=None, host=HOST, branch="main", group="g", parent=None):
        """A work repo whose origin is a bare repo; the remote URL is host/group/name, which git reads as a path."""
        bare = self.tmp / "origins" / host / group / f"{name}-{parent or ''}.git"
        work = (self.repos / (parent or "")) / name
        bare.mkdir(parents=True)
        work.mkdir(parents=True)
        subprocess.run(["git", "init", "-q", "--bare", "-b", branch, str(bare)], check=True, env=GIT)
        subprocess.run(["git", "init", "-q", "-b", branch, str(work)], check=True, env=GIT)
        for f, text in {**BASE, **(files or {})}.items():
            if text is not None:
                (work / f).parent.mkdir(parents=True, exist_ok=True)
                (work / f).write_text(text)
        (work / host).symlink_to(self.tmp / "origins" / host)  # so the relative URL resolves from the repo dir
        url = f"{host}/{group}/{name}-{parent or ''}.git"
        git(work, "remote", "add", "origin", url)
        git(work, "add", "-A", ".")
        git(work, "commit", "-q", "-m", "x")
        git(work, "push", "-q", "origin", branch)
        git(work, "remote", "set-head", "origin", branch)  # a clone sets it; --offline reads it
        return work

    def run_doctor(self, *args, env=None):
        home = self.tmp / "home"
        (home / ".local/bin").mkdir(parents=True, exist_ok=True)
        cfg = {"LEVELS": self.levels, "TODAY": TODAY, "STATE": self.tmp / "last.tsv", "RULES": self.tmp / "rules"}
        cfg.update(ROOT=self.repos, HOME_HOST=HOST, **self.src)
        e = {**GIT, "HOME": str(home), **{f"AGENTS_DOCTOR_{k}": str(v) for k, v in cfg.items()}}
        e.update(env or {})
        p = subprocess.run(["python3", "-I", str(DOCTOR), *args], capture_output=True, text=True, env=e)
        self.assertNotIn("Traceback", p.stderr)
        return p.returncode, p.stdout

    def heads(self, out):
        """[(severity, repo, rule)] of the finding lines."""
        pat = r"^(DRIFT|WARN|ERROR|WAIVED|ok) (\S+) (?:@ \w+ \(origin/\S+\)(?: \(offline\))? )?(\S+?)(?: \[new\])?$"
        return [m.groups() for m in map(re.compile(pat).match, out.splitlines()) if m]


KEYLESS = re.compile(r"(?<=## Git profile\n\n```text\n).*?(?=```\n)", re.S)


def edit(path, old, new):
    sub = (lambda t: old.sub(new, t)) if hasattr(old, "sub") else (lambda t: t.replace(old, new))
    return lambda files: {**files, path: sub(files[path])}


# rule -> (mutation of the project-template files, extra levels.tsv text, expected severity, expected exit)
CASES = {
    "profile.present": (edit("CLAUDE.md", "## Git profile", "## Git settings"), "full", "DRIFT", 1),
    "profile.parse": (lambda f: edit("CLAUDE.md", KEYLESS, "no keys here\n")(f), None, "DRIFT", 1),
    "profile.keys": (edit("CLAUDE.md", "issue-first:", "issue-frist: yes\nissue-first:"), None, "DRIFT", 1),
    "profile.auto-merge": (edit("CLAUDE.md", "issue-first:", "auto-merge: docs,bogus\nissue-first:"), None, "DRIFT", 1),
    "makefile.contract": (edit("Makefile", "\nlint:", "\nlintx:"), None, "DRIFT", 1),
    "makefile.push-gate": (lambda f: {**f, "Makefile": f["Makefile"] + "\naudit/push:\n\t@:\n"}, None, "WARN", 0),
    "gate.target": (edit("CLAUDE.md", "gate: make audit", "gate: make nope"), "light", "DRIFT", 1),
    "renovate.preset": (lambda f: {**f, "renovate.json": '{"extends": ["config:recommended"]}'}, None, "DRIFT", 1),
    "claude-md.size": (lambda f: {**f, "CLAUDE.md": f["CLAUDE.md"] + "x" * 13000}, None, "WARN", 0),
    "skills.shadow": (lambda f: {**f, ".claude/skills/git-flow/SKILL.md": "x"}, None, "DRIFT", 1),
    "rules.paths": (lambda f: {**f, ".claude/rules/a.md": '---\npaths:\n  - "nothing/**"\n---\n'}, None, "DRIFT", 1),
    "level.unknown": (edit("CLAUDE.md", "## Git profile", "## Git settings"), None, "ERROR", 2),
    "waiver.reason": (edit("CLAUDE.md", "issue-first:", "waive: renovate.preset\nissue-first:"), None, "ERROR", 2),
    "waiver.unknown-id": (edit("CLAUDE.md", "issue-first:", "waive: no.such because\nissue-first:"), None, "ERROR", 2),
    "waiver.stale": (edit("CLAUDE.md", "issue-first:", "waive: claude-md.size big\nissue-first:"), None, "WARN", 0),
}
OTHER_TESTS = {"rules.user-paths": "test_user_rules", "path.shadow": "test_machine"}  # cases that don't edit one repo
OTHER_TESTS.update(dict.fromkeys(("git.version", "git.system", "git.tag-guard"), "test_machine_git"))
BUDGET_TESTS = ROOT / "scripts/check-budgets-test.sh"


class Rules(Sandbox):
    def test_baseline_is_project_template_at_full(self):
        self.repo("tpl")
        code, out = self.run_doctor(str(self.repos / "tpl"))
        self.assertEqual(self.heads(out), [("WARN", "tpl", "makefile.push-gate")], out)  # no audit/push target yet
        self.assertEqual(code, 0)

    def test_every_rule_has_a_mutation(self):
        ids = re.findall(r"^### (\S+)$", (AGENTS / "standard.md").read_text(), re.M)
        for rid in ids:
            with self.subTest(rule=rid):
                if rid.startswith("budget."):
                    self.assertIn(rid, BUDGET_TESTS.read_text(), f"{rid} has no case in check-budgets-test.sh")
                else:
                    self.assertIn(rid, {**CASES, **OTHER_TESTS}, f"rule {rid} has no mutation case")

    def test_mutation_per_rule(self):
        for rid, (mutate, level, sev, code) in CASES.items():
            with self.subTest(rule=rid):
                self.setUp()
                work = self.repo("m", mutate(BASE))
                if level:
                    self.levels.write_text(f"{self.url(work)}\t{level}\n")
                got, out = self.run_doctor(str(work))
                self.assertIn((sev, "m", rid), self.heads(out), out)
                self.assertEqual(got, code, out)
                self.assertRegex(out, r"  what: .+\n  why:  .+\n  fix:  .+" if rid != "level.unknown" else "  what:")

    def url(self, work):
        cmd = ["git", "-C", str(work), "remote", "get-url", "origin"]
        return doctor.norm_url(subprocess.run(cmd, capture_output=True, text=True, env=GIT).stdout)

    def test_push_gate_passes_with_target_and_hook(self):
        hook = "repos:\n  - hooks:\n      - entry: make audit/push\n        stages: [pre-push]\n"
        self.repo("m", {"Makefile": BASE["Makefile"] + "\naudit/push:\n\t@:\n", ".pre-commit-config.yaml": hook})
        self.assertEqual(self.heads(self.run_doctor(str(self.repos / "m"))[1]), [])

    def test_new_rule_warns_for_30_days(self):
        self.repo("m", edit("CLAUDE.md", "issue-first:", "issue-frist: yes\nissue-first:")(BASE))
        _, out = self.run_doctor(str(self.repos / "m"), env={"AGENTS_DOCTOR_TODAY": "2026-12-20"})  # added 2026-12-16
        self.assertIn(("WARN", "m", "profile.keys"), self.heads(out))
        self.assertEqual(self.run_doctor(str(self.repos / "m"))[0], 1)

    def test_levels_file_gives_level_and_waivers(self):
        a = self.repo("a", {"renovate.json": "{}"})
        self.levels.write_text(f"{self.url(a)}\tnone\n")
        self.assertEqual(self.run_doctor(str(a))[0], 0)
        self.levels.write_text(f"{self.url(a)}\tfull\trenovate.preset:team choice;level.x:\n")
        code, out = self.run_doctor(str(a), "-v")
        self.assertIn(("WAIVED", "a", "renovate.preset"), self.heads(out))
        self.assertIn(("ERROR", "a", "waiver.unknown-id"), self.heads(out))
        self.assertEqual(code, 2)

    def test_user_rules(self):
        self.repo("m")
        (self.tmp / "rules/r.md").write_text('---\npaths:\n  - "**/Makefile"\n  - "**/*.nowhere"\n---\n')
        code, out = self.run_doctor()
        self.assertRegex(out, r"(?m)^DRIFT \(user rules\) rules.user-paths")
        self.assertIn("r.md paths entry **/*.nowhere", out)
        self.assertEqual(code, 1)
        self.assertNotIn("**/Makefile", out)

    def test_machine(self):
        home = self.tmp / "home"
        (home / ".local/bin").mkdir(parents=True)
        for d in ("shadow", "bin"):
            (self.tmp / d).mkdir()
        for p in (home / ".local/bin/foo", self.tmp / "shadow/foo"):
            p.write_text("#!/bin/sh\n")
            p.chmod(0o755)
        fake = self.tmp / "bin/chezmoi"
        fake.write_text(f"#!/bin/sh\necho {home}/.local/bin/foo\necho {home}/.local/bin/gone\n")
        fake.chmod(0o755)
        path = f"{self.tmp}/shadow:{self.tmp}/bin:{home}/.local/bin:{os.environ['PATH']}"
        code, out = self.run_doctor("machine", env={**self.good_git(), "PATH": path})
        self.assertEqual(self.heads(out), [("DRIFT", "machine", "path.shadow")] * 2, out)  # foo shadowed, gone missing
        self.assertEqual(code, 1)

    def good_git(self, version="2.56.1"):
        """A machine whose git passes: a git naming `version`, /usr/bin/git linking into mise's dir, and the hook in the
        global config. Returns the doctor's env."""
        home, mise = self.tmp / "home", self.tmp / "mise-git/2.56.1/bin"
        for d in (home / ".config/git", mise, self.tmp / "bin", self.tmp / "usr"):
            d.mkdir(parents=True, exist_ok=True)
        real = shutil.which("git")
        fake = f'#!/bin/sh\n[ "$1" != --version ] || {{ echo "git version {version}"; exit 0; }}\nexec {real} "$@"\n'
        (self.tmp / "bin/git").write_text(fake)
        (mise / "git").write_text(fake)
        guard = home / ".config/git/tag-push-guard.sh"
        guard.write_text("#!/bin/sh\n")
        for p in (self.tmp / "bin/git", mise / "git", guard):
            p.chmod(0o755)
        (self.tmp / "usr/git").unlink(missing_ok=True)
        (self.tmp / "usr/git").symlink_to(mise / "git")
        hook = '[hook "tag-push-guard"]\n\tevent = pre-push\n\tcommand = ~/.config/git/tag-push-guard.sh\n'
        (home / ".config/git/config").write_text(hook)
        env = {"PATH": f"{self.tmp}/bin:{os.environ['PATH']}"}
        env.update(AGENTS_DOCTOR_USR_GIT=str(self.tmp / "usr/git"), AGENTS_DOCTOR_MISE_GIT=str(self.tmp / "mise-git"))
        return env

    def machine_git(self, env):
        """(exit, the git.* rules reported) of `agents-doctor machine`."""
        code, out = self.run_doctor("machine", env=env)
        return code, sorted({rule for _, _, rule in self.heads(out) if rule.startswith("git.")}), out

    def test_machine_git(self):
        config = self.tmp / "home/.config/git/config"
        guard = self.tmp / "home/.config/git/tag-push-guard.sh"
        self.assertEqual(self.machine_git(self.good_git())[1], [])
        code, rules, out = self.machine_git(self.good_git("2.53.0"))
        self.assertEqual((code, rules), (2, ["git.version"]), out)
        for name, mutate in (
            ("no section", lambda: config.write_text("")),
            ("another event", lambda: config.write_text(config.read_text().replace("pre-push", "pre-commit"))),
            ("disabled", lambda: config.write_text(config.read_text() + "\tenabled = false\n")),
            ("script not executable", lambda: guard.chmod(0o644)),
        ):
            with self.subTest(name):
                env = self.good_git()
                mutate()
                code, rules, out = self.machine_git(env)
                self.assertEqual((code, rules), (2, ["git.tag-guard"]), out)

    @unittest.skipUnless(sys.platform == "linux", "macOS keeps Homebrew's git")
    def test_machine_git_system(self):
        usr = self.tmp / "usr/git"
        for name, mutate in (
            ("apt's file", lambda: (usr.unlink(), usr.write_text("x"))),
            ("a link elsewhere", lambda: (usr.unlink(), usr.symlink_to(self.tmp / "bin/git"))),
            ("a dangling link", lambda: (self.tmp / "mise-git/2.56.1/bin/git").unlink()),
        ):
            with self.subTest(name):
                env = self.good_git()
                mutate()
                code, rules, out = self.machine_git(env)
                self.assertEqual((code, rules), (2, ["git.system"]), out)

    def test_makefile_targets_are_read_per_line_and_double_colons_count(self):
        hidden = BASE["Makefile"].replace("\naudit:", "\nauditx:") + "\nifdef CI\n# audit: x\nendif\n"
        self.repo("a", {"Makefile": hidden})
        self.repo("b", {"Makefile": BASE["Makefile"].replace("\nhelp:", "\nhelp::")})
        out = self.run_doctor(str(self.repos / "a"), str(self.repos / "b"))[1]
        self.assertEqual(
            [h for h in self.heads(out) if h[2] == "makefile.contract"], [("DRIFT", "a", "makefile.contract")]
        )
        self.assertIn("Makefile target audit is missing", out)

    def test_profile_and_renovate_spellings(self):
        spaced = edit("CLAUDE.md", "issue-first:", "auto-merge: docs, planned\nissue-first:")(BASE)
        self.repo("a", {**spaced, "renovate.json": None, ".renovaterc": BASE["renovate.json"]})
        self.repo("b", {"renovate.json": None, "renovate.json5": f"{{extends: ['{doctor.PRESETS[1]}']}}"})
        self.repo("c", {"renovate.json": None, "renovate.json5": "{extends: ['config:base']}"})
        got = self.heads(self.run_doctor(*(str(self.repos / n) for n in "abc"))[1])
        self.assertEqual([h for h in got if h[2] != "makefile.push-gate"], [("DRIFT", "c", "renovate.preset")])


class Behaviour(Sandbox):
    def test_new_marker_disappears_on_the_second_full_run(self):
        self.repo("m", {"renovate.json": "{}"})
        first, second = self.run_doctor()[1], self.run_doctor()[1]
        self.assertIn("renovate.preset [new]", first)
        self.assertNotIn("[new]", second)

    def test_offline_marks_lines_and_a_slashed_branch_survives(self):
        work = self.repo("m", branch="rel/1")
        self.assertIn("(origin/rel/1)", self.run_doctor(str(work))[1])
        shutil.rmtree(self.tmp / "origins")  # the origin is gone: only the last fetched ref is left
        code, out = self.run_doctor(str(work), "--offline")
        self.assertIn("(origin/rel/1) (offline) makefile.push-gate", out)
        self.assertEqual(code, 0)
        code, out = self.run_doctor(str(work))
        self.assertEqual((code, self.heads(out)), (2, [("ERROR", "m", "origin")]))
        self.assertIn("cannot read origin", out)

    def test_digest_hides_other_hosts_even_with_the_same_basename(self):
        for host, parent in ((HOST, "a"), ("other.test", "b")):
            self.repo("same", {"renovate.json": "{}"}, host=host, parent=parent)
        full = self.run_doctor()[1].count("DRIFT same")
        code, out = self.run_doctor("--digest")
        self.assertEqual((full, out.count("DRIFT same")), (2, 1), out)
        self.assertIn("other forges: 1 at level full", out)
        self.assertEqual(code, 1)

    def test_digest_shows_path_less_errors_and_unreadable_origins_of_the_home_host_only(self):
        self.repo("mine")
        self.repo("theirs", host="other.test")
        self.levels.write_text("not a levels line\n")
        for host, name in ((HOST, "mine"), ("other.test", "theirs")):
            shutil.rmtree(self.tmp / "origins" / host / "g" / f"{name}-.git")
        code, out = self.run_doctor("--digest")
        self.assertEqual(sorted(self.heads(out)), [("ERROR", "levels", "level.unknown"), ("ERROR", "mine", "origin")])
        self.assertNotIn("theirs", out)
        self.assertIn("other forges: 1 error(s)", out)
        self.assertEqual(code, 2)

    def test_user_rules_are_skipped_when_a_repo_could_not_be_read(self):
        self.repo("a")
        self.repo("b")
        shutil.rmtree(self.tmp / "origins" / HOST / "g" / "b-.git")
        (self.tmp / "rules/r.md").write_text('---\npaths:\n  - "**/*.nowhere"\n---\n')
        code, out = self.run_doctor()
        self.assertRegex(out, r"(?m)^ERROR \(user rules\) rules.user-paths")
        self.assertIn("skipped: 1 repo(s) unread", out)
        self.assertNotIn("DRIFT (user rules)", out)
        self.assertEqual(code, 2)

    def test_agents_md_names_both_renovate_presets(self):
        text = (AGENTS / "AGENTS.md").read_text()
        for preset in doctor.PRESETS:  # the first is written out, the second as `:stable` after it
            base, _, name = preset.rpartition(":")
            self.assertIn(base, text)
            self.assertIn(f"`:{name}`" if name != "fast" else preset, text)

    def test_python_39_syntax(self):  # no 3.9 interpreter here: parse for it (uv/mise had none)
        ast.parse(DOCTOR.read_text(), feature_version=(3, 9))


class Unparseable(Sandbox):
    def fails(self, what, **src):
        good = dict(self.src)
        self.src.update(src)
        code, out = self.run_doctor(str(self.repos / "m"))
        self.src = good
        self.assertEqual(code, 2, f"{what}: {out}")
        self.assertIn("ERROR", out, what)

    def setUp(self):
        super().setUp()
        self.repo("m")

    def write(self, name, text):
        (self.tmp / name).write_text(text)
        return self.tmp / name

    def test_sources(self):
        std = (AGENTS / "standard.md").read_text()
        no_block = PROFILE_MD.read_text().replace("```text", "```")
        self.fails("profile.md without its block", PROFILE_MD=self.write("p.md", no_block))
        self.fails("Makefile.base without the contract line", MAKEFILE_BASE=self.write("m", "x:\n"))
        (self.tmp / "noskills").mkdir()
        self.fails("empty skills dir", SKILLS=self.tmp / "noskills")
        self.fails("unknown key", STANDARD=self.write("s1", std.replace("- severity:", "- sevrity:", 1)))
        self.fails("missing key", STANDARD=self.write("s2", re.sub(r"^- why: .*\n", "", std, count=1, flags=re.M)))
        self.fails("duplicate ID", STANDARD=self.write("s3", std + "\n### profile.present\n"))
        self.fails(
            "rule with no check", STANDARD=self.write("s4", std.replace("### skills.shadow", "### skills.shadowed"))
        )
        self.levels.write_text("not a levels line\n")
        self.fails("bad levels line")


class ParserTie(unittest.TestCase):
    # One list of profile texts; devflow's read_profile and the doctor's parse_block must agree on each: the same keys,
    # or devflow dies and the doctor names why (profile.parse). A change to devflow's parser adds its cases here.
    FIXTURES = {
        "normal": ("CLAUDE.md", "# T\n\n## Git profile\nissue-first: yes\nmerge: squash  # why\n\n## Next\nx: y\n"),
        "AGENTS.md only": ("AGENTS.md", "## Git profile\nbranch: <type>/<slug>\n"),
        "no profile": ("CLAUDE.md", "# T\n\nno heading\n"),
        "comment after a value": ("CLAUDE.md", "## Git profile\nrelease: page # note: x\n"),
        "repeated key": ("CLAUDE.md", "## Git profile\nwaive: a b\nwaive: c d\ntags: none\n"),
        "fenced": ("CLAUDE.md", "## Git profile\n\n```text\nissue-first: yes\nmerge: squash\n```\n"),
        "heading repeated in the fence": (
            "CLAUDE.md",
            "## Git profile\n\n```text\n## Git profile\nissue-first: yes\n```\n",
        ),
        "empty block": ("CLAUDE.md", "# f\n\n## Git profile\n\n## Next\n\ndefault-branch: develop\n"),
        "prose block": ("CLAUDE.md", "# f\n\n## Git profile\n\nWe use the usual flow.\n"),
        "unclosed fence": ("CLAUDE.md", "## Git profile\n\n```text\nissue-first: yes\n\n## Deploy\n\nbranch: x\n"),
        "heading only in a fence": ("CLAUDE.md", "# f\n\n```text\n## Git profile\nissue-first: yes\n```\n"),
    }

    def test_same_keys_or_both_refuse(self):
        for name, (fname, text) in self.FIXTURES.items():
            with self.subTest(name), tempfile.TemporaryDirectory() as d, contextlib.redirect_stderr(io.StringIO()):
                (pathlib.Path(d) / fname).write_text(text)
                pairs, problem = doctor.parse_block(text)
                if problem:
                    with self.assertRaises(SystemExit):
                        devflow.read_profile(pathlib.Path(d))
                else:
                    self.assertEqual(dict(pairs or []), devflow.read_profile(pathlib.Path(d)))


class ProfileParse(Sandbox):
    def test_reasons(self):
        for name, text, why in (
            ("keyless", "## Git profile\n\nWe use the usual flow.\n", "no 'key: value' line"),
            ("unclosed", "## Git profile\n\n```text\nissue-first: yes\n", "an unclosed fenced block"),
        ):
            self.repo(name, {"CLAUDE.md": text})
            self.levels.write_text(f"{self.url(self.repos / name)}\tfull\n")
            code, out = self.run_doctor(str(self.repos / name))
            self.assertIn(("DRIFT", name, "profile.parse"), self.heads(out), out)
            self.assertIn(why, out)
            self.assertEqual(code, 1)

    url = Rules.url


if __name__ == "__main__":
    unittest.main()
