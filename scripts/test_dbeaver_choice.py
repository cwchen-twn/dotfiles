"""Which DBeaver .deb the desktop role picks, and whether it installs it (make test/dbeaver-choice).

Runs the role's own dbeaver-choose.yml on scripts/fixtures/dbeaver/releases.json, a cut-down real response of the
GitHub releases API, with dpkg-query's answers as written here.
"""

import json
import os
import pathlib
import subprocess
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
CHOOSE = ROOT / "ansible/roles/desktop/tasks/dbeaver-choose.yml"
RELEASES = json.loads((ROOT / "scripts/fixtures/dbeaver/releases.json").read_text())


def release(tag):
    return next(r for r in RELEASES if r["tag_name"] == tag)


# (name, releases as listed, dpkg-query's output, version chosen, installed or not)
CASES = [
    ("as captured, current", RELEASES, "installed 26.3.1", "26.3.1", False),
    ("older installed", RELEASES, "installed 26.3.0", "26.3.1", True),
    ("older line listed first", [release("26.2.5.2"), release("26.3.1")], "installed 26.3.0", "26.3.1", True),
    ("order reversed", RELEASES[::-1], "installed 26.3.1", "26.3.1", False),
    ("four parts over three", [release("26.2.5"), release("26.2.5.2")], "installed 26.2.5", "26.2.5.2", True),
    ("newer installed (release withdrawn)", [release("26.3.0")], "installed 26.3.1", "26.3.0", False),
    ("not installed", RELEASES, "", "26.3.1", True),
    ("removed, config files left", RELEASES, "config-files 26.3.1", "26.3.1", True),
]


class Choice(unittest.TestCase):
    def test_cases(self):
        tasks = []
        for name, releases, installed, version, wanted in CASES:
            given = {"dbeaver_rel": {"json": releases}, "dbeaver_installed": {"stdout": installed}}
            tasks.append({"ansible.builtin.include_tasks": str(CHOOSE), "vars": given})
            expected = f"dbeaver-ce-{version}-linux-x86_64.deb"
            that = [f"dbeaver_deb.name == '{expected}'", f"dbeaver_wanted == {wanted}"]
            tasks.append({"name": name, "ansible.builtin.assert": {"that": that}})
        with tempfile.TemporaryDirectory() as tmp:
            tmp = pathlib.Path(tmp)
            # JSON is YAML
            (tmp / "play.yml").write_text(json.dumps([{"hosts": "localhost", "gather_facts": False, "tasks": tasks}]))
            env = dict(os.environ, ANSIBLE_HOME=str(tmp / "a"), ANSIBLE_LOCAL_TEMP=str(tmp / "a/tmp"))
            command = [os.environ.get("ANSIBLE_PLAYBOOK", "ansible-playbook"), "-i", "localhost,", "-c", "local"]
            run = subprocess.run(
                command + [str(tmp / "play.yml")],
                env=env,
                cwd=tmp,
                stdin=subprocess.DEVNULL,
                capture_output=True,
                text=True,
            )
            self.assertEqual(run.returncode, 0, run.stdout + run.stderr)
            self.assertIn(f"ok={4 * len(CASES) + len(CASES)} ", run.stdout)


if __name__ == "__main__":
    unittest.main()
