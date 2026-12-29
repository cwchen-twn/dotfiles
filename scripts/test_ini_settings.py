"""ansible/library/ini_settings.py against community.general.ini_file (make test/ini-settings).

The reference is the installed ini_file's own do_ini, called once per setting as the playbook's loops did, so this
needs the Python of ansible-playbook (the Makefile picks it). scripts/fixtures/ini-settings/ holds real captures of the
managed files, cut down, with the home directory renamed to /home/user; the edge cases are written here. One play runs
the module through Ansible: check mode, the mode, a second run.
"""

import importlib.util
import json
import os
import pathlib
import random
import shutil
import subprocess
import sys
import tempfile
import unittest

from ansible_collections.community.general.plugins.modules import ini_file

sys.dont_write_bytecode = True  # a __pycache__ beside the module would sit inside ansible/

ROOT = pathlib.Path(__file__).resolve().parent.parent
FIXTURES = ROOT / "scripts/fixtures/ini-settings"


def load():
    spec = importlib.util.spec_from_file_location("ini_settings", ROOT / "ansible/library/ini_settings.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


OURS = load()


class Module:
    """What do_ini and ini_settings use of an AnsibleModule."""

    _diff = False

    def __init__(self, tmpdir, check_mode=False):
        self.tmpdir, self.check_mode = tmpdir, check_mode

    def atomic_move(self, src, dest):
        os.replace(src, dest)

    def fail_json(self, **kwargs):
        raise AssertionError(kwargs)


def setting(section, option, value=None):
    if value is None:
        return {"section": section, "option": option, "state": "absent"}
    return {"section": section, "option": option, "value": str(value), "state": "present"}


DESKTOP = "Default Applications"
# What the lxqt and macbook roles write, one list per fixture.
MANAGED = {
    "lxqt.conf": [
        setting("General", "theme", "dark"),
        setting("General", "icon_theme", "Papirus-Dark"),
        setting("General", "palette_override", "true"),
        setting("Palette", "base_color", "#2e2e2d"),
        setting("Palette", "window_text_color", "#f9f9f9"),
        setting("Screensaver", "lock_command", "loginctl lock-session"),
    ],
    "session.conf": [
        setting("Environment", "GDK_SCALE"),
        setting("Environment", "GDK_DPI_SCALE"),
        setting("Environment", "BROWSER", "brave-browser"),
        setting("Environment", "SAL_USE_VCLPLUGIN", "qt6"),
        setting("General", "lock_screen_before_power_actions", "false"),
        setting("Environment", "TERM", "kitty"),
    ],
    "panel.conf": [
        setting("quicklaunch", "apps\\size", 2),
        setting("mainmenu", "favorites\\size", 2),
        setting("quicklaunch", "apps\\1\\desktop", "/usr/share/applications/pcmanfm-qt.desktop"),
        setting("mainmenu", "favorites\\1\\desktopFile", "/usr/share/applications/pcmanfm-qt.desktop"),
        setting("quicklaunch", "apps\\2\\desktop", "/usr/share/applications/kitty.desktop"),
        setting("mainmenu", "favorites\\2\\desktopFile", "/usr/share/applications/kitty.desktop"),
        setting("panel1", "plugins", "mainmenu, taskbar, worldclock"),
        setting("General", "preferred_backend", "labwc:wlroots"),
        setting("cpuload", "type", "cpuload"),
        setting("panel1", "panelSize", 32),
    ],
    "mimeapps.list": [
        setting(DESKTOP, "text/html", "brave-browser.desktop"),
        setting(DESKTOP, "x-scheme-handler/http", "brave-browser.desktop"),
        setting(DESKTOP, "application/pdf", "org.pwmt.zathura-pdf-poppler.desktop"),
        setting(DESKTOP, "application/vnd.ms-word.document.macroEnabled.12", "libreoffice-writer.desktop"),
        setting(DESKTOP, "text/markdown", "nvim-md.desktop"),
    ],
    "lxqt-mimeapps.list": [
        setting(DESKTOP, "application/docbook+xml", "libreoffice-writer.desktop"),
        setting(DESKTOP, "x-scheme-handler/mailto", "thunderbird.desktop"),
        setting(DESKTOP, "text/html", "brave-browser.desktop"),
    ],
    "settings.ini": [
        setting("Settings", "gtk-theme-name", "Adwaita-dark"),
        setting("Settings", "gtk-application-prefer-dark-theme", 1),
    ],
    "lxqt-powermanagement.conf": [
        setting("General", "enableLidWatcher", "false"),
        setting("General", "enableBatteryWatcher", "true"),
        setting("General", "powerLowAction", 1),
        setting("General", "powerLowLevel", 5),
    ],
}

# (name, content or None for a missing file, settings)
EDGES = [
    ("missing file", None, [setting("General", "a", 1), setting("General", "b", 2), setting("Other", "c", 3)]),
    ("missing file, removal only", None, [setting("General", "a")]),
    ("empty file", "", [setting("General", "a", 1)]),
    ("empty file, removal only", "", [setting("General", "a")]),
    ("missing section", "[One]\na=1\n", [setting("Two", "a", 2)]),
    ("other spacing", "[S]\n  a  =  1\nb =1\n", [setting("S", "a", 1), setting("S", "b", 2)]),
    ("commented out", "[S]\n# a=old\nb=2\n; a = 1\n", [setting("S", "a", 1)]),
    ("commented out only", "[S]\n#a=old\n", [setting("S", "a", 1)]),
    ("prose naming the option", "[S]\n# a\n; about a\nb=2\n", [setting("S", "a", 1)]),
    ("duplicate lines", "[S]\na=1\nb=2\na=3\n#a=4\n", [setting("S", "a", 3)]),
    ("duplicate settings", "[S]\na=0\n", [setting("S", "a", 1), setting("S", "a", 2)]),
    ("duplicate settings ending where they began", "[S]\na=2\n", [setting("S", "a", 1), setting("S", "a", 2)]),
    ("backslashes", "[q]\napps\\1\\desktop=/old\n", [setting("q", "apps\\1\\desktop", "/a\\b")]),
    ("= ; , in values", "[S]\na=x=y; z, w\n", [setting("S", "a", "k=v; l, m"), setting("S", "b", "#1=2;")]),
    ("empty value", "[S]\na=1\nb\n", [setting("S", "a", ""), setting("S", "b", "")]),
    ("repeated section", "[S]\na=1\n[T]\nx=1\n[S]\na=2\nb=2\n", [setting("S", "b", 9), setting("S", "a", 9)]),
    ("empty section", "[S]\n\n[T]\nx=1\n", [setting("S", "a", 1)]),
    ("comments at the section's end", "[S]\nb=1\n# tail\n\n[T]\n", [setting("S", "a", 1)]),
    ("no trailing newline", "[S]\na=1", [setting("S", "a", 1)]),
    ("no trailing newline, removal of nothing", "[S]\na=1", [setting("S", "z")]),
    ("keys before any section", "a=top\n# x\n[S]\nb=1\n", [setting("S", "a", 1)]),
    ("header with spaces and a tail", "[ S ] # note\nb=1\n", [setting("S", "b", 2)]),
    ("section name with spaces around", "[S]\nb=1\n", [setting(" S ", "b", 2)]),
    ("removal", "[S]\na=1\n#a=2\nb=3\n a = 4\n", [setting("S", "a")]),
    ("removal then set", "[S]\na=1\n", [setting("S", "a"), setting("S", "a", 2)]),
    ("CRLF and BOM", "\ufeff[S]\r\na=1\r\n", [setting("S", "a", 2)]),
    ("CRLF and BOM, unchanged", "\ufeff[S]\r\na=1\r\n", [setting("S", "a", 1)]),
]


class Comparison(unittest.TestCase):
    def setUp(self):
        self.tmp = pathlib.Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.tmp)

    def file(self, name, content):
        path = self.tmp / name / "sub" / "f.conf"
        shutil.rmtree(path.parent, ignore_errors=True)
        if content is not None:
            path.parent.mkdir(parents=True)
            path.write_bytes(content.encode())
        return path

    def reference(self, content, settings, sep):
        """ini_file, one call per setting: (the file's bytes or None, whether a call reported a change)."""
        path = self.file("reference", content)
        changed = False
        for s in settings:
            values = [] if s["state"] == "absent" else [s["value"]]
            result = ini_file.do_ini(
                Module(str(self.tmp)),
                str(path),
                section=s["section"],
                option=s["option"],
                values=values,
                state=s["state"],
                no_extra_spaces=sep,
            )
            changed = result[0] or changed
        return (path.read_bytes() if path.exists() else None), changed

    def ours(self, content, settings, sep, check_mode=False):
        path = self.file("ours", content)
        changed, labels, _, _ = OURS.ini_settings(Module(str(self.tmp), check_mode), str(path), settings, sep)
        self.assertEqual(changed, bool(labels))
        return (path.read_bytes() if path.exists() else None), changed

    def compare(self, content, settings, sep=True):
        """The same bytes as ini_file leaves, on a first run and on a second one; returns ours of the first."""
        was = None if content is None else content.encode()
        expected, reported = self.reference(content, settings, sep)
        got, changed = self.ours(content, settings, sep)
        self.assertEqual(got, expected)
        # One call reports a change of the file; ini_file's calls could also undo each other.
        differs = reported and expected != was
        self.assertEqual(changed, differs)
        self.assertEqual(self.ours(content, settings, sep, check_mode=True), (was, differs))
        return got

    def stable(self, content, settings, sep=True):
        """compare, and a second run changes nothing."""
        got = self.compare(content, settings, sep)
        text = None if got is None else got.decode()
        self.assertEqual(self.ours(text, settings, sep), (got, False))

    def test_managed_keys_on_captured_files(self):
        self.assertEqual({p.name for p in FIXTURES.iterdir()}, set(MANAGED))
        for name, settings in MANAGED.items():
            content = (FIXTURES / name).read_text()
            for sep in (True, False):
                with self.subTest(name=name, no_extra_spaces=sep):
                    self.stable(content, settings, sep)
            with self.subTest(name=name, case="missing"):
                self.stable(None, settings)

    def test_edge_cases(self):
        for name, content, settings in EDGES:
            for sep in (True, False):
                with self.subTest(name=name, no_extra_spaces=sep):
                    # "removal then set" moves the line to the section's end each time, as ini_file's two calls do.
                    check = self.compare if name == "removal then set" else self.stable
                    check(content, settings, sep)

    def test_random_files(self):
        rng = random.Random(485)
        lines = ["[S]", "[T]", "[ S ]", "", "  ", "# c", "; a", "#a", "a", "a=1", "a = 2", "#a=1", " ;a =2", "b=1"]
        for case in range(600):
            content = "\n".join(rng.choices(lines, k=rng.randrange(9))) + rng.choice(["", "\n"])
            settings = [
                setting(rng.choice(["S", "T", "U"]), rng.choice("ab"), rng.choice(["1", "2", "", None]))
                for _ in range(rng.randrange(1, 5))
            ]
            with self.subTest(case=case, content=content, settings=settings):
                sep = rng.choice([True, False])
                got = self.compare(content, settings, sep)
                # A second run too: contradicting settings keep moving lines, in ini_file and here alike.
                if got is not None:
                    self.compare(got.decode(), settings, sep)


PLAY = """
- hosts: localhost
  connection: local
  gather_facts: false
  tasks:
    - name: Check mode
      ini_settings: &write
        path: "{{ file }}"
        settings: "{{ settings }}"
        no_extra_spaces: true
        mode: "0600"
      check_mode: true
      diff: true
      register: dry
    - ansible.builtin.stat: { path: "{{ file }}" }
      register: after_dry
    - name: Write
      ini_settings: *write
      register: wrote
    - ansible.builtin.stat: { path: "{{ file }}" }
      register: written
    - name: Again
      ini_settings: *write
      register: again
    - ansible.builtin.assert:
        that:
          - dry is changed and not after_dry.stat.exists
          - dry.diff.after == lookup('file', file, rstrip=False)
          - wrote is changed and written.stat.mode == '0600'
          - again is not changed
"""


class Play(unittest.TestCase):
    def test_through_ansible(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp = pathlib.Path(tmp)
            (tmp / "play.yml").write_text(PLAY)
            file = tmp / "home" / "new" / "f.conf"
            settings = [setting("S", "a", 1), setting("S", "b\\1", "x=y; z"), setting("S", "gone")]
            env = dict(
                os.environ,
                ANSIBLE_LIBRARY=str(ROOT / "ansible/library"),
                ANSIBLE_HOME=str(tmp / ".ansible"),
                ANSIBLE_LOCAL_TEMP=str(tmp / ".ansible/tmp"),
                ANSIBLE_REMOTE_TEMP=str(tmp / ".ansible/remote"),
            )
            command = [os.environ.get("ANSIBLE_PLAYBOOK", "ansible-playbook"), "-i", "localhost,"]
            command += ["-e", json.dumps({"file": str(file), "settings": settings})]
            command += ["-e", "ansible_python_interpreter={{ ansible_playbook_python }}", str(tmp / "play.yml")]
            run = subprocess.run(command, env=env, cwd=tmp, stdin=subprocess.DEVNULL, capture_output=True, text=True)
            self.assertEqual(run.returncode, 0, run.stdout + run.stderr)
            self.assertEqual(file.read_text(), "\n[S]\na=1\nb\\1=x=y; z\n")


if __name__ == "__main__":
    unittest.main()
