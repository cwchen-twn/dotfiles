"""check-ansible-no-log.py on copies of the real ansible/ tree, each broken one way (make test/no-log)."""

import contextlib
import importlib.util
import io
import pathlib
import shutil
import subprocess
import sys
import tempfile
import unittest
import unittest.mock

import yaml

ROOT = pathlib.Path(__file__).resolve().parent.parent
CHECK = ROOT / "scripts/check-ansible-no-log.py"
SPEC = importlib.util.spec_from_file_location("check_ansible_no_log", CHECK)
MODULE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MODULE)
EXTRA = "roles/desktop/tasks/apps/extra.yml"
TOKEN_TASK = (
    "- name: Ask\n  ansible.builtin.uri:\n    url: http://localhost/\n    headers: '{{ github_api_headers }}'\n"
)
UNPROTECTED = 'task "Ask": holds the token without `no_log: true`'


def indent(text, spaces):
    return "".join(f"{' ' * spaces}{line}\n" for line in text.splitlines())


def mappings(value):
    if isinstance(value, dict):
        yield value
        value = list(value.values())
    if isinstance(value, list):
        for item in value:
            yield from mappings(item)


def token_tasks(data):
    """The tasks of a parsed file that carry the token."""
    return [
        task
        for task in mappings(data)
        if "name" in task and "block" not in task and "hosts" not in task and "github_api_headers }}" in str(task)
    ]


class NoLog(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = pathlib.Path(tmp.name)
        self.ansible = self.root / "ansible"
        shutil.copytree(ROOT / "ansible", self.ansible, ignore=shutil.ignore_patterns(".ansible", "__pycache__"))
        # A refusal below then comes from what the test changed.
        self.passes()

    def check(self):
        """The check's exit code and errors, run in this process: a new Python for each case takes most of the time."""
        errors = io.StringIO()
        with unittest.mock.patch.object(sys, "argv", [str(CHECK), str(self.root)]), contextlib.redirect_stderr(errors):
            code = MODULE.main()
        return subprocess.CompletedProcess([], code, stderr=errors.getvalue())

    def passes(self):
        done = self.check()
        self.assertEqual((done.returncode, done.stderr), (0, ""))

    def fails(self, *expected):
        done = self.check()
        self.assertEqual(done.returncode, 1, done.stderr)
        for message in expected:
            self.assertIn(message, done.stderr)
        return done.stderr

    def write(self, relative, text):
        path = self.ansible / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)
        return str(path)

    def test_the_program_exits_with_the_result(self):
        command = [sys.executable, "-I", str(CHECK), str(self.root)]
        done = subprocess.run(command, capture_output=True, text=True)
        self.assertEqual((done.returncode, done.stderr), (0, ""))
        path = self.write(EXTRA, TOKEN_TASK)
        done = subprocess.run(command, capture_output=True, text=True)
        self.assertEqual((done.returncode, done.stderr), (1, f"{path}: {UNPROTECTED}\n"))

    def test_each_token_task_of_the_tree_needs_its_no_log(self):
        found = [
            (path, number)
            for path in sorted(self.ansible.rglob("*.yml"))
            for number in range(len(token_tasks(yaml.safe_load(path.read_text()))))
        ]
        self.assertTrue(found)
        for path, number in found:
            original = path.read_text()
            for value in (None, False, "{{ true }}"):
                data = yaml.safe_load(original)
                task = token_tasks(data)[number]
                self.assertIs(task.pop("no_log"), True)
                if value is not None:
                    task["no_log"] = value
                path.write_text(yaml.safe_dump(data, sort_keys=False))
                with self.subTest(path=path.name, task=task["name"], no_log=value):
                    self.fails(f'{path}: task "{task["name"]}": holds the token without `no_log: true`')
            path.write_text(original)

    def test_no_log_is_inherited_from_a_block(self):
        inner = indent(TOKEN_TASK, 4)
        self.write(EXTRA, f"- no_log: true\n  block:\n    - block:\n{indent(inner, 4)}")
        self.passes()
        path = self.write(EXTRA, f"- block:\n{inner}")
        self.fails(f"{path}: {UNPROTECTED}")

    def test_a_task_overrides_an_inherited_no_log(self):
        path = self.write(EXTRA, f"- no_log: true\n  block:\n{indent(TOKEN_TASK + '  no_log: false', 4)}")
        self.fails(f"{path}: {UNPROTECTED}")

    def test_rescue_and_always_tasks_are_checked(self):
        for section in ("rescue", "always"):
            text = f"- block:\n    - ansible.builtin.debug: {{ msg: ok }}\n  {section}:\n{indent(TOKEN_TASK, 4)}"
            path = self.write(EXTRA, text)
            with self.subTest(section):
                self.fails(f"{path}: {UNPROTECTED}")

    def test_a_blocks_own_keywords_reach_all_its_tasks(self):
        for keyword in ("vars: { h: '{{ github_api_headers }}' }", "when: lookup('env', 'GITHUB_TOKEN')"):
            path = self.write(EXTRA, f"- {keyword}\n  block:\n    - name: Ask\n      ansible.builtin.ping:\n")
            with self.subTest(keyword):
                self.fails(f"{path}: {UNPROTECTED}")

    def test_play_sections_are_checked_and_inherit_the_plays_no_log(self):
        for section in ("tasks", "pre_tasks", "post_tasks", "handlers"):
            body = f"  {section}:\n{indent(TOKEN_TASK, 4)}"
            with self.subTest(section):
                self.write("extra.yml", f"- hosts: localhost\n  no_log: true\n{body}")
                self.passes()
                path = self.write("extra.yml", f"- hosts: localhost\n{body}")
                self.fails(f"{path}: {UNPROTECTED}")

    def test_a_handlers_file_is_checked(self):
        path = self.write("roles/desktop/handlers/main.yml", TOKEN_TASK)
        self.fails(f"{path}: {UNPROTECTED}")

    def test_a_token_in_a_play_outside_its_tasks_fails(self):
        for text, key in (
            ("- name: P\n  hosts: localhost\n  vars: { h: '{{ github_api_headers }}' }\n", "vars"),
            ("- name: P\n  hosts: localhost\n  environment: { T: \"{{ lookup('env', 'GITHUB_TOKEN') }}\" }\n", "env"),
            ("- name: P\n  hosts: localhost\n  roles: [{ role: x, h: '{{ github_api_headers }}' }]\n", "roles"),
        ):
            path = self.write("extra.yml", f"{text}  no_log: true\n")
            with self.subTest(key):
                self.fails(f'{path}: play "P": the token is in `{key}')
        path = self.write("extra.yml", "- ansible.builtin.import_playbook: x.yml\n  vars: { h: GITHUB_TOKEN }\n")
        self.fails(f"{path}: play #1: the token is in `vars`")

    def test_a_token_that_is_passed_on_fails_even_with_no_log(self):
        names = ["include_tasks", "include_role", "import_tasks", "import_role", "import_playbook"]
        names += ["set_fact", "set_stats", "add_host"]
        for prefix in ("", "ansible.builtin.", "ansible.legacy."):
            for name in names:
                text = f"- name: Pass\n  {prefix}{name}: {{ x: '{{{{ github_api_headers }}}}' }}\n  no_log: true\n"
                path = self.write(EXTRA, text)
                with self.subTest(prefix + name):
                    self.fails(f'{path}: task "Pass": {prefix}{name} passes the token on')
        path = self.write(EXTRA, "- name: Pass\n  action: set_fact h={{ github_api_headers }}\n  no_log: true\n")
        self.fails(f'{path}: task "Pass": set_fact passes the token on')
        block = "- no_log: true\n  vars: { h: '{{ github_api_headers }}' }\n  block:\n"
        path = self.write(EXTRA, f"{block}    - name: Pass\n      ansible.builtin.include_tasks: other.yml\n")
        self.fails(f'{path}: task "Pass": ansible.builtin.include_tasks passes the token on')

    def test_a_token_that_sudo_logs_fails_even_with_no_log(self):
        environment = "environment: { T: \"{{ lookup('env', 'GITHUB_TOKEN') }}\" }"
        path = self.write(EXTRA, f"- name: Env\n  ansible.builtin.ping:\n  {environment}\n  no_log: true\n")
        self.fails(f'{path}: task "Env": holds the token under an `environment`')
        block = f"- name: Env\n  {environment}\n  no_log: true\n  block:\n    - ansible.builtin.ping:\n"
        path = self.write(EXTRA, block)
        self.fails(f'{path}: task "Env": holds the token under an `environment`')
        # Under another name, from the block's vars.
        block = "- no_log: true\n  vars: { h: '{{ github_api_headers }}' }\n  block:\n"
        task = "    - name: Env\n      ansible.builtin.ping:\n      environment: { T: '{{ h }}' }\n"
        path = self.write(EXTRA, block + task)
        self.fails(f'{path}: task "Env": holds the token under an `environment`')
        # An inherited environment, which the task's own variables fill in.
        task = "- name: Env\n  ansible.builtin.ping:\n  vars: { h: '{{ github_api_headers }}' }\n  no_log: true\n"
        parent = "environment: { T: '{{ h }}' }\n"
        self.write(EXTRA, f"- block:\n{indent(task, 4)}")
        self.passes()
        path = self.write(EXTRA, f"- {parent}  block:\n{indent(task, 4)}")
        self.fails(f'{path}: task "Env": holds the token under an `environment`')
        self.write(EXTRA, "- ansible.builtin.ping:\n")
        path = self.write("extra.yml", f"- hosts: localhost\n  {parent}  tasks:\n{indent(task, 4)}")
        self.fails(f'{path}: task "Env": holds the token under an `environment`')
        pathlib.Path(path).unlink()
        for prefix in ("", "ansible.builtin.", "ansible.legacy."):
            for name in ("raw", "script", "reboot"):
                text = f"- name: Run\n  {prefix}{name}: x {{{{ github_api_headers }}}}\n  no_log: true\n"
                path = self.write(EXTRA, text)
                with self.subTest(prefix + name):
                    self.fails(f'{path}: task "Run": {prefix}{name} has the token in a command')

    def test_the_whole_environment_holds_the_token_and_one_variable_does_not(self):
        for value, held in (
            ("ansible_facts['env']", True),
            ("ansible_facts.env | to_json", True),
            ("ansible_env.items()", True),
            ("ansible_facts | to_json", True),
            ("ansible_facts.get('env')", True),
            ("ansible_facts.setdefault('env', {})", True),
            ("ansible_facts[name]", True),
            ("hostvars['h']['ansible_facts']['env']", True),
            ("hostvars['h']['ansible_facts']", True),
            ("hostvars['h']['ansible_facts']['env'].HOME", False),
            ("hostvars['h']['ansible_facts']['os_family']", False),
            ("ansible_facts['os_family']", False),
            ("ansible_facts.os_family", False),
            ("ansible_facts.environment", False),
            ("ansible_facts['env'].SUDO_USER", False),
            ("ansible_facts.env['HOME']", False),
            ("ansible_env.HOME", False),
            ("ansible_environment", False),
        ):
            path = self.write(EXTRA, f'- name: Ask\n  ansible.builtin.uri: {{ body: "{{{{ {value} }}}}" }}\n')
            with self.subTest(value):
                if held:
                    self.fails(f"{path}: {UNPROTECTED}")
                else:
                    self.passes()

    def test_a_token_in_other_yaml_fails(self):
        for relative, text, message in (
            ("roles/x/defaults/main.yml", "headers: '{{ github_api_headers }}'\n", "the token is in `headers`"),
            ("roles/x/vars/main.yml", "github_api_headers: GITHUB_TOKEN\n", "the token is in `github_api_headers`"),
            ("vars/other.yml", "GITHUB_TOKEN: x\n", "the token is in `GITHUB_TOKEN`"),
            ("vars/list.yml", "- '{{ github_api_headers }}'\n", "neither tasks nor plays"),
        ):
            path = self.write(relative, text)
            with self.subTest(relative):
                self.fails(f"{path}: ", message)
            pathlib.Path(path).unlink()
        definitions = self.ansible / "vars/main.yml"
        definitions.write_text(definitions.read_text() + "other_headers: '{{ github_api_headers }}'\n")
        self.fails(f"{definitions}: the token is in `other_headers`")

    def test_a_token_in_a_file_that_is_not_yaml_fails(self):
        for relative, text in (
            ("roles/x/templates/a.j2", "# $GITHUB_TOKEN\n"),
            ("roles/x/templates/a.j2", "{{ ansible_facts['env'] | to_json }}\n"),
            ("roles/x/files/a.sh", "# $GITHUB_TOKEN\n"),
            ("inventory", "# $GITHUB_TOKEN\n"),
        ):
            path = self.write(relative, text)
            with self.subTest(relative, text=text):
                self.fails(f"{path}: the token is in a file that isn't YAML")
            pathlib.Path(path).unlink()

    def test_ansible_lints_cache_is_skipped(self):
        self.write(".ansible/a.sh", "GITHUB_TOKEN\n")
        self.passes()

    def test_unparsable_yaml_is_reported_once_and_not_quoted(self):
        path = self.write(EXTRA, "- name: a\n  x: [GITHUB_TOKEN secretvalue\n")
        errors = self.fails(f"{path}:3: cannot read this YAML")
        self.assertEqual(errors.count(path), 1, errors)
        self.assertNotIn("secretvalue", errors)

    def test_a_comment_is_no_mention(self):
        self.write(EXTRA, "# github_api_headers GITHUB_TOKEN\n- ansible.builtin.ping: # GITHUB_TOKEN\n")
        self.passes()

    def test_no_task_with_the_token_fails(self):
        shutil.rmtree(self.ansible / "roles")
        self.fails(f"{self.ansible}: no task holds the token")


if __name__ == "__main__":
    unittest.main()
