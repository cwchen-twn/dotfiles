"""Optional desktop apps that fail to install don't block, and are tried again (make test/optional-apps).

Wrapper: the desktop role's own optional-apps.yml and optional-app.yml, run unprivileged with a stand-in app that works
and one that fails. Retry: ansible/optional-apps.yml with stand-in apps and roles and a stub dpkg. Gestures: the
libinput-gestures tasks on a local repository whose `make install` can be made to fail. Scripts:
run_onchange_after_10-ansible and run_after_95-optional-apps as rendered, applied by the real chezmoi into a scratch
home, with a stub ansible-playbook that writes and removes the failure records.
"""

import concurrent.futures
import json
import os
import pathlib
import shutil
import socket
import subprocess
import sys
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
TASKS = ROOT / "ansible/roles/desktop/tasks"
SCRIPTS = ["run_onchange_after_10-ansible.sh", "run_after_95-optional-apps.sh"]
PLAYBOOK = os.environ.get("ANSIBLE_PLAYBOOK", "ansible-playbook")

# A git hook or `git rebase -x` exports GIT_DIR and friends, which would send the git calls of the fixture, and of the
# tasks' git module, to the real repository.
for name in [name for name in os.environ if name.startswith("GIT_")]:
    del os.environ[name]


def known_apps():
    command = ["chezmoi", "execute-template", "--source", str(ROOT / "home"), "--config", "/dev/null"]
    command += ["--config-format", "toml"]
    template = '{{ range (include (joinPath .chezmoi.workingTree "ansible/vars/main.yml") | fromYaml).optional_apps }}'
    run = subprocess.run(command, input=template + "{{ . }}\n{{ end }}", capture_output=True, text=True, check=True)
    return run.stdout.split()


def run(command, env, **kwargs):
    return subprocess.run(command, env=env, stdin=subprocess.DEVNULL, capture_output=True, text=True, **kwargs)


PLAY = """
- hosts: localhost
  connection: local
  gather_facts: false
  vars:
    optional_apps: [works, breaks, secret, unselected]
    desktop: [works, breaks, secret]
    gui: true
  tasks:
    - ansible.builtin.include_tasks: tasks/optional-apps.yml
    - ansible.builtin.copy: { dest: "{{ went_on }}", content: "yes", mode: "0644" }
"""


class Wrapper(unittest.TestCase):
    def test_a_failed_app_is_recorded_and_the_play_goes_on(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp = pathlib.Path(tmp)
            (tmp / "tasks/apps").mkdir(parents=True)
            for name in ("optional-apps.yml", "optional-app.yml"):
                shutil.copy(TASKS / name, tmp / "tasks" / name)
            (tmp / "tasks/apps/works.yml").write_text("- ansible.builtin.debug: { msg: installed }\n")
            (tmp / "tasks/apps/breaks.yml").write_text(
                "- name: Download it\n  ansible.builtin.command: /nonexistent\n  changed_when: false\n"
            )
            # Nothing listens there once the socket is closed.
            with socket.socket() as closed:
                closed.bind(("127.0.0.1", 0))
                port = closed.getsockname()[1]
            # The real header, from a token with a newline inside: Python's error for such a header quotes it.
            definitions = (ROOT / "ansible/vars/main.yml").read_text().splitlines()
            (headers,) = [line for line in definitions if line.startswith("github_api_headers:")]
            (tmp / "tasks/apps/secret.yml").write_text(
                "- name: Ask for releases\n  ansible.builtin.uri:\n"
                f"    url: http://127.0.0.1:{port}/\n    use_proxy: false\n"
                '    headers: "{{ github_api_headers }}"\n'
                "  no_log: true\n"
            )
            self.assertEqual(PLAY.count("  tasks:\n"), 1)
            (selected,) = [line for line in definitions if line.startswith("selected_apps:")]
            (tmp / "play.yml").write_text(PLAY.replace("  tasks:\n", f"    {headers}\n    {selected}\n  tasks:\n"))
            failed = tmp / "state/failed-apps"
            failed.mkdir(parents=True)
            (failed / "works").write_text("an earlier run\n")
            env = dict(os.environ, ANSIBLE_HOME=str(tmp / "a"), ANSIBLE_LOCAL_TEMP=str(tmp / "a/tmp"))
            env.update(ANSIBLE_REMOTE_TEMP=str(tmp / "a/remote"), GITHUB_TOKEN="fakefirst\nfakesecond")
            command = [PLAYBOOK, "-i", "localhost,", "-e", f"failed_apps_dir={failed}", "-e", f"went_on={tmp}/went-on"]
            command += ["-e", "ansible_python_interpreter={{ ansible_playbook_python }}", str(tmp / "play.yml")]
            play = run(command, env, cwd=tmp)
            self.assertEqual(play.returncode, 0, play.stdout + play.stderr)
            self.assertEqual(sorted(p.name for p in failed.iterdir()), ["breaks", "secret"])
            self.assertEqual((failed / "breaks").read_text(), "Download it\n")
            self.assertIn('breaks failed at \\"Download it\\"', play.stdout)
            self.assertIn('secret failed at \\"Ask for releases\\": Status code was -1', play.stdout)
            self.assertIn("Connection refused", play.stdout)
            # Ansible's own line is censored, so no_log was in effect when the message above got the error.
            self.assertIn("'no_log: true' was specified", play.stdout)
            for part in env["GITHUB_TOKEN"].split():
                self.assertNotIn(part, play.stdout + play.stderr)
            self.assertTrue((tmp / "went-on").exists())

    def test_a_machine_without_a_gui_installs_only_its_headless_apps(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp = pathlib.Path(tmp)
            (tmp / "tasks/apps").mkdir(parents=True)
            for name in ("optional-apps.yml", "optional-app.yml"):
                shutil.copy(TASKS / name, tmp / "tasks" / name)
            for name in ("headless", "windowed"):
                (tmp / f"tasks/apps/{name}.yml").write_text(
                    f"- ansible.builtin.copy: {{ dest: {tmp}/{name}, content: x, mode: '0644' }}\n"
                )
            definitions = (ROOT / "ansible/vars/main.yml").read_text().splitlines()
            (selected,) = [line for line in definitions if line.startswith("selected_apps:")]
            (tmp / "play.yml").write_text(
                "- hosts: localhost\n  connection: local\n  gather_facts: false\n"
                f"  vars:\n    {selected}\n  tasks:\n    - ansible.builtin.include_tasks: tasks/optional-apps.yml\n"
            )
            both = ["headless", "windowed"]
            for gui, installed in [(False, ["headless"]), (True, both)]:
                for name in both:
                    (tmp / name).unlink(missing_ok=True)
                given = {"gui": gui, "desktop": both, "headless_apps": ["headless"], "optional_apps": both}
                given["failed_apps_dir"] = str(tmp / "failed")
                done = ansible(tmp, tmp / "play.yml", [json.dumps(given)])
                self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
                self.assertEqual([name for name in both if (tmp / name).exists()], installed, done.stdout)

    def test_each_optional_app_has_its_tasks(self):
        self.assertEqual(sorted(p.stem for p in (TASKS / "apps").glob("*.yml")), sorted(known_apps()))


def ansible(tmp, play, extra=(), env=None):
    """One unprivileged ansible-playbook run of `play`, its state under `tmp`."""
    env = dict(os.environ, ANSIBLE_HOME=str(tmp / "a"), ANSIBLE_LOCAL_TEMP=str(tmp / "a/tmp"), **(env or {}))
    env.update(ANSIBLE_REMOTE_TEMP=str(tmp / "a/remote"))
    command = [PLAYBOOK, "-i", "localhost,", "-e", "ansible_python_interpreter={{ ansible_playbook_python }}"]
    for value in extra:
        command += ["-e", value]
    return run(command + [str(play)], env, cwd=tmp)


def rewrite(source, target, replacements):
    """`source` copied to `target` with each replaced; a text that isn't there any more fails the test."""
    text = source.read_text()
    for old, new in replacements:
        assert old in text, f"{source}: no {old!r}"
        text = text.replace(old, new)
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text(text)


BROKEN = "- name: Download it\n  ansible.builtin.command: /nonexistent\n  changed_when: false\n"


class Retry(unittest.TestCase):
    def retry(self, apps, dpkg_status=0, lxqt_fails=False):
        """ansible/optional-apps.yml for `apps` ({name: works}): (the run, records left, what lxqt was run with)."""
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        tmp = pathlib.Path(tmp.name)
        play = tmp / "ansible/optional-apps.yml"
        lists = "ansible.builtin.apt: { update_cache: true }"
        rewrite(ROOT / "ansible/optional-apps.yml", play, [(lists, "ansible.builtin.debug: { msg: lists }")])
        rewrite(ROOT / "ansible/vars/main.yml", tmp / "ansible/vars/main.yml", [])
        tasks = tmp / "ansible/roles/desktop/tasks"
        for name in ("optional-apps.yml", "optional-app.yml"):
            rewrite(TASKS / name, tasks / name, [])
        (tasks / "apps").mkdir()
        for name, works in apps.items():
            (tasks / f"apps/{name}.yml").write_text("- ansible.builtin.debug: { msg: ok }\n" if works else BROKEN)
        stand_ins = {
            "boottheme/tasks/images.yml": "- ansible.builtin.set_fact: { boottheme_bg: { wallpaper: w.jpg } }\n",
            "lxqt/tasks/main.yml": "- ansible.builtin.copy:\n"
            f"    dest: {tmp}/lxqt\n"
            "    content: \"{{ desktop | join(' ') }} {{ boottheme_bg.wallpaper }}\"\n"
            '    mode: "0644"\n',
        }
        for name, text in stand_ins.items():
            path = tmp / "ansible/roles" / name
            path.parent.mkdir(parents=True)
            path.write_text(text + (BROKEN if lxqt_fails and name.startswith("lxqt") else ""))
        dpkg = tmp / "bin/dpkg"
        dpkg.parent.mkdir()
        dpkg.write_text(f'#!/bin/sh\necho "$*" >>{tmp}/dpkg.log\nexit {dpkg_status}\n')
        dpkg.chmod(0o755)
        failed = tmp / "failed"
        failed.mkdir()
        for name in apps:
            (failed / name).write_text("an earlier run\n")
        selections = {"desktop": ["kitty", *apps, "unselected"], "retry_apps": list(apps)}
        selections.update(optional_apps=[*apps, "unselected"], failed_apps_dir=str(failed), ansible_become=False)
        selections.update(dpkg_retry_delay=0, gui=True, hidpi=False)
        done = ansible(tmp, play, [json.dumps(selections)], {"PATH": f"{dpkg.parent}:{os.environ['PATH']}"})
        calls = set((tmp / "dpkg.log").read_text().splitlines())
        self.assertEqual(calls, {"--configure -a"}, done.stdout + done.stderr)
        lxqt = tmp / "lxqt"
        return done, sorted(p.name for p in failed.iterdir()), lxqt.read_text() if lxqt.exists() else None

    def test_lxqt_runs_with_the_full_selection_when_an_app_installed(self):
        done, records, lxqt = self.retry({"works": True, "breaks": False})
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertEqual((records, lxqt), (["breaks"], "kitty works breaks unselected w.jpg"))

    def test_lxqt_is_skipped_when_every_app_fails(self):
        done, records, lxqt = self.retry({"breaks": False})
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertEqual((records, lxqt), (["breaks"], None))

    def test_a_package_that_stays_unconfigured_does_not_stop_the_apps(self):
        done, records, lxqt = self.retry({"works": True, "breaks": False}, dpkg_status=1)
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertEqual((records, lxqt), (["breaks"], "kitty works breaks unselected w.jpg"))

    def test_the_record_stays_until_lxqt_has_listed_the_app(self):
        done, records, _ = self.retry({"works": True}, lxqt_fails=True)
        self.assertNotEqual(done.returncode, 0)
        self.assertEqual(records, ["works"])

    def test_only_an_installed_and_configured_package_counts(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp = pathlib.Path(tmp)
            query = tmp / "bin/dpkg-query"
            query.parent.mkdir()
            query.write_text('#!/bin/sh\nprintf %s "$DEB_STATUS"\n')
            query.chmod(0o755)
            play = tmp / "play.yml"
            play.write_text(
                "- hosts: localhost\n  connection: local\n  gather_facts: false\n  tasks:\n"
                f"    - ansible.builtin.include_tasks: {TASKS}/deb-installed.yml\n"
                "      vars: { deb_package: stand-in }\n"
            )
            for status, good in {"installed": True, "half-configured": False, "": False}.items():
                env = {"PATH": f"{query.parent}:{os.environ['PATH']}", "DEB_STATUS": status}
                done = ansible(tmp, play, env=env)
                self.assertEqual(done.returncode == 0, good, status + done.stdout + done.stderr)
        # The real format string, on a package that every Debian has.
        real = "dpkg-query --show --showformat=${db:Status-Status}"
        self.assertIn(real, (TASKS / "deb-installed.yml").read_text())
        if shutil.which("dpkg-query"):
            shown = run([*real.split(), "dpkg"], dict(os.environ))
            self.assertEqual(shown.stdout, "installed", shown.stderr)


class Gestures(unittest.TestCase):
    def test_a_failed_install_of_a_new_tag_is_installed_by_the_next_run(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp = pathlib.Path(tmp)
            repo, binary, stamp, log = tmp / "repo", tmp / "bin/gestures", tmp / "stamp", tmp / "installs"
            repo.mkdir()
            git = ["git", "-C", str(repo), "-c", "user.name=t", "-c", "user.email=t@example.invalid"]
            env = dict(os.environ, GIT_CONFIG_GLOBAL="/dev/null", GIT_CONFIG_SYSTEM="/dev/null")
            subprocess.run(git + ["init", "-q"], env=env, check=True)
            for tag in ("2.81", "2.82"):
                (repo / "Makefile").write_text(
                    f'install:\n\ttest -z "$$FAIL_INSTALL"\n\tmkdir -p {binary.parent}\n'
                    f'\ttest -n "$$SILENT_FAIL" || cp libinput-gestures {binary}\n\techo {tag} >>{log}\n'
                )
                (repo / "libinput-gestures").write_text(f"{tag}\n")
                for command in (["add", "Makefile", "libinput-gestures"], ["commit", "-qm", tag], ["tag", tag]):
                    subprocess.run(git + command, env=env, check=True)
            tasks = tmp / "gestures.yml"
            user = 'ansible.builtin.user: { name: "{{ user }}", groups: input, append: true }'
            rewrite(
                TASKS / "apps/libinput-gestures.yml",
                tasks,
                [
                    ("https://github.com/bulletmark/libinput-gestures.git", str(repo)),
                    ("/usr/local/src/libinput-gestures.installed", str(stamp)),
                    ("/usr/local/src/libinput-gestures", str(tmp / "clone")),
                    ("/usr/bin/libinput-gestures", str(binary)),
                    (user, "ansible.builtin.debug: { msg: group }"),
                ],
            )
            play = tmp / "play.yml"
            play.write_text(
                f"- hosts: localhost\n  connection: local\n  gather_facts: false\n  tasks:\n"
                f"    - ansible.builtin.include_tasks: {tasks}\n"
            )

            def apply(*extra, **variables):
                done = ansible(tmp, play, extra, dict(env, **variables))
                return done.returncode == 0, stamp.read_text().strip() if stamp.exists() else None

            self.assertEqual(apply(), (True, "2.81"))
            self.assertEqual(apply(), (True, "2.81"))
            self.assertEqual(log.read_text(), "2.81\n")
            self.assertEqual(apply("gestures_version=2.82", FAIL_INSTALL="1"), (False, "2.81"))
            # Upstream's installer exits 0 when it couldn't write a file.
            self.assertEqual(apply("gestures_version=2.82", SILENT_FAIL="1"), (False, "2.81"))
            self.assertEqual(apply("gestures_version=2.82"), (True, "2.82"))
            self.assertEqual(log.read_text(), "2.81\n2.82\n2.82\n")


# Records what it was called with, then leaves the records as $STUB says: "fail" writes dbeaver's, "work" removes it.
STUB = """#!/bin/sh
echo "$*" >>"$HOME/playbook.log"
dir=$HOME/.local/state/dotfiles/failed-apps
mkdir -p "$dir"
case $STUB in
    fail) echo stub >"$dir/dbeaver" ;;
    work) rm -f "$dir/dbeaver" ;;
    crash) exit 4 ;;
esac
"""


class Scripts(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.tmp = pathlib.Path(tmp.name)
        self.home = self.tmp / "home"
        self.failed = self.home / ".local/state/dotfiles/failed-apps"
        bin_dir = self.tmp / "bin"
        scripts = self.tmp / "source/.chezmoiscripts"
        for directory in (self.home, bin_dir, scripts):
            directory.mkdir(parents=True)
        for name, body in {"ansible-playbook": STUB, "ansible-doc": "#!/bin/sh\n", "gh": "#!/bin/sh\nexit 1\n"}.items():
            (bin_dir / name).write_text(body)
            (bin_dir / name).chmod(0o755)
        self.config = self.tmp / "chezmoi.toml"
        self.config.write_text(
            '[data]\ndevops = []\nruntimes = []\nextras = []\ndesktop = ["kitty", "dbeaver", "zapfast"]\n'
            'gui = true\nrole = "laptop"\nhidpi = false\n'
        )
        self.env = {"PATH": f"{bin_dir}:{os.environ['PATH']}", "HOME": str(self.home)}
        for name in ("CONFIG", "DATA", "CACHE", "STATE"):
            self.env[f"XDG_{name}_HOME"] = str(self.tmp / name)
        for name in SCRIPTS:
            template = (ROOT / "home/.chezmoiscripts" / f"{name}.tmpl").read_text()
            command = ["chezmoi", "execute-template", "--source", str(ROOT / "home"), "--config", str(self.config)]
            rendered = subprocess.run(command, input=template, env=self.env, capture_output=True, text=True)
            self.assertEqual(rendered.returncode, 0, rendered.stderr)
            text = rendered.stdout
            real = "/etc/apt/preferences.d/apt-listbugs"
            self.assertIn(real, text)
            (scripts / name).write_text(text.replace(real, str(self.tmp / "pins")))

    def apply(self, stub):
        """chezmoi apply of the two scripts: (the run, the playbooks it ran)."""
        log = self.home / "playbook.log"
        log.unlink(missing_ok=True)
        command = ["chezmoi", "apply", "--no-tty", "--source", str(self.tmp / "source"), "--config", str(self.config)]
        command += ["--destination", str(self.home), "--persistent-state", str(self.tmp / "state.boltdb")]
        done = run(command, dict(self.env, STUB=stub))
        return done, log.read_text().splitlines() if log.exists() else []

    def records(self):
        return sorted(p.name for p in self.failed.iterdir())

    def test_failure_is_reported_retried_and_cleared(self):
        # The apply that ran the playbook: named, not tried again.
        done, ran = self.apply("fail")
        self.assertNotEqual(done.returncode, 0)
        self.assertIn("Optional apps not installed, or not in the panel yet: dbeaver", done.stderr)
        self.assertEqual([line.split()[0] for line in ran], ["setup.yml"])
        # The next one tries only that app, without the full playbook.
        done, ran = self.apply("fail")
        self.assertNotEqual(done.returncode, 0)
        self.assertIn("Optional apps not installed, or not in the panel yet: dbeaver", done.stderr)
        selections = (
            '{"desktop":["kitty","dbeaver","zapfast"],"device_role":"laptop","devops":[],"extras":[],"gui":true,'
            '"hidpi":false,"runtimes":[]}'
        )
        self.assertEqual(ran, [f'optional-apps.yml --ask-become-pass -e {selections} -e {{"retry_apps": ["dbeaver"]}}'])
        # A playbook that dies before the app keeps the record.
        done, ran = self.apply("crash")
        self.assertNotEqual(done.returncode, 0)
        self.assertEqual(self.records(), ["dbeaver"])
        done, ran = self.apply("work")
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertEqual(len(ran), 1)
        self.assertEqual(self.records(), [])
        done, ran = self.apply("work")
        self.assertEqual((done.returncode, ran), (0, []), done.stderr)

    def test_apt_listbugs_pins_are_printed_with_a_failed_app(self):
        stanza = "Package: stand-in\\nPin-Priority: -30000\\n"
        (self.tmp / "pins").write_text(stanza)
        # The playbook itself failing: the 10 script prints them.
        done, _ = self.apply("crash")
        self.assertNotEqual(done.returncode, 0)
        self.assertEqual(done.stderr.count(stanza), 1, done.stderr)
        # A rescued app, in the same apply and on a retry: the last script does.
        for _ in range(2):
            done, _ = self.apply("fail")
            self.assertEqual(done.stderr.count(stanza), 1, done.stderr)
        done, _ = self.apply("work")
        self.assertEqual((done.returncode, done.stderr.count(stanza)), (0, 0), done.stderr)

    def test_records_of_deselected_and_unknown_apps_are_dropped(self):
        done, _ = self.apply("work")
        self.assertEqual(done.returncode, 0, done.stderr)
        for name in ("obsidian", "kitty", "dbeaver zapfast", "$(touch x)"):
            (self.failed / name).write_text("stale\n")
        done, ran = self.apply("work")
        self.assertEqual((done.returncode, ran), (0, []), done.stderr)
        self.assertEqual(self.records(), [])


class Environment(unittest.TestCase):
    def test_an_exported_git_dir_is_left_alone(self):
        with tempfile.TemporaryDirectory() as tmp:
            decoy = pathlib.Path(tmp) / "decoy"
            subprocess.run(["git", "init", "-q", str(decoy)], check=True)
            config = (decoy / ".git/config").read_text()
            env = dict(os.environ, GIT_DIR=str(decoy / ".git"), GIT_INDEX_FILE=str(decoy / ".git/index"))
            done = run([sys.executable, "-I", __file__, "Gestures"], env)
            self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
            self.assertEqual((decoy / ".git/config").read_text(), config)
            self.assertFalse((decoy / ".git/index").exists())
            self.assertEqual(list((decoy / ".git/refs/tags").iterdir()), [])


def test_ids(suite):
    return [
        name for item in suite for name in (test_ids(item) if isinstance(item, unittest.TestSuite) else [item.id()])
    ]


def main():
    """Every test of this file in its own process, four at a time: most of the time is Ansible starting."""
    names = [
        name.removeprefix("__main__.") for name in test_ids(unittest.defaultTestLoader.loadTestsFromName("__main__"))
    ]
    with concurrent.futures.ThreadPoolExecutor(4) as pool:
        runs = list(pool.map(lambda name: run([sys.executable, "-I", __file__, name], dict(os.environ)), names))
    for name, done in zip(names, runs, strict=True):
        print(f"{name}: {'ok' if done.returncode == 0 else 'FAILED'}")
        if done.returncode:
            print(done.stdout + done.stderr)
    return not names or any(done.returncode for done in runs)


if __name__ == "__main__":
    sys.exit(unittest.main() if len(sys.argv) > 1 else main())
