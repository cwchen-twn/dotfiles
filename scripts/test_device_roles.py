"""What device_role changes in the Ansible tasks, as the role table of issue #499 has it (make test/device-roles).

Takes the arguments of the tasks that depend on the role from the role files themselves and has ansible-playbook
template them with `debug`, for each role: nothing is installed or changed. A laptop's two files are compared whole,
as they must stay what they were before roles. Then each condition is broken, to see that the check notices.
"""

import base64
import json
import os
import pathlib
import re
import subprocess
import tempfile
import unittest

import yaml

ROOT = pathlib.Path(__file__).resolve().parent.parent
ROLES = ("laptop", "desktop", "dev-server")
UPGRADES = "Reboot and AC power by role; drop superseded kernels; security only on testing"
# (file, task name): the tasks the table is about
TASKS = {
    "upgrades": ("ansible/roles/base/tasks/main.yml", UPGRADES),
    "earlyoom": ("ansible/roles/base/tasks/main.yml", "Earlyoom options"),
    "sleep": ("ansible/roles/base/tasks/main.yml", "Sleep targets masked on a dev-server only"),
    "docker": ("ansible/roles/devops/tasks/main.yml", "Docker at boot on a dev-server only"),
    "postgres": ("ansible/roles/postgres/tasks/main.yml", "Postgres at boot on a dev-server only"),
    "dropin": ("ansible/roles/base/tasks/main.yml", "Apt services run on any power, except on a laptop"),
    "no_dropin": ("ansible/roles/base/tasks/main.yml", "Apt services back to AC power only, on a laptop"),
    "assert": ("ansible/setup.yml", "The choices of this machine are given"),
}
AVOID = "Xwayland|labwc|weston|sddm|sddm-helper|lxqt-session|systemd|sshd"
LAPTOP_UPGRADES = """// Managed by the dotfiles (ansible base role). See the comment there.
Unattended-Upgrade::Automatic-Reboot "false";
Unattended-Upgrade::OnlyOnACPower "true";
Unattended-Upgrade::Skip-Updates-On-Metered-Connections "true";
Unattended-Upgrade::Remove-Unused-Kernel-Packages "true";
Unattended-Upgrade::Remove-New-Unused-Dependencies "true";
#clear Unattended-Upgrade::Origins-Pattern;
Unattended-Upgrade::Origins-Pattern {
        "origin=Debian,codename=${distro_codename}-security,label=Debian-Security";
};
"""


def find(node, name):
    """The task called `name` anywhere under `node` (a task list, a block or a play)."""
    if isinstance(node, list):
        return next((found for item in node if (found := find(item, name))), None)
    if not isinstance(node, dict):
        return None
    if node.get("name") == name:
        return node
    return next((found for key in ("tasks", "pre_tasks", "block") if (found := find(node.get(key), name))), None)


def load_tasks():
    tasks = {}
    for key, (path, name) in TASKS.items():
        task = find(yaml.safe_load((ROOT / path).read_text()), name)
        assert task, f"{path}: no task {name!r}"
        module = next(k for k in task if k.startswith("ansible.builtin."))
        tasks[key] = (task[module], task.get("loop"), task.get("vars", {}), task.get("when", True))
    return tasks


def run_playbook(plays):
    with tempfile.TemporaryDirectory() as tmp:
        tmp = pathlib.Path(tmp)
        # JSON is YAML
        (tmp / "play.yml").write_text(json.dumps(plays))
        env = dict(os.environ, ANSIBLE_HOME=str(tmp / "a"), ANSIBLE_LOCAL_TEMP=str(tmp / "a/tmp"))
        command = [os.environ.get("ANSIBLE_PLAYBOOK", "ansible-playbook"), "-i", "localhost,", "-c", "local"]
        return subprocess.run(
            command + [str(tmp / "play.yml")],
            env=env,
            cwd=tmp,
            stdin=subprocess.DEVNULL,
            capture_output=True,
            text=True,
        )


def render(tasks):
    """{(role, key): the task's arguments, one per loop item}, as ansible-playbook templates them."""
    with tempfile.TemporaryDirectory() as tmp:
        out = pathlib.Path(tmp)
        plays = []
        for role in ROLES:
            steps, templated = [], {}
            for key, (args, loop, task_vars, when) in tasks.items():
                if key == "assert":
                    continue
                # debug templates the arguments as a module would get them (an omitted one is gone); they are then
                # written to a file, so that nothing is read back out of Ansible's log
                step = {
                    "name": f"{role} {key}",
                    "ansible.builtin.debug": {"msg": "{{ module_args }}"},
                    "vars": {**task_vars, "module_args": args},
                    "loop": loop or ["once"],
                    "when": when,
                    "register": f"templated_{key}",
                }
                steps.append(step)
                ran = f"templated_{key}.results | rejectattr('skipped', 'defined')"
                templated[key] = f"{{{{ {ran} | map(attribute='msg') | list }}}}"
            write = {"dest": str(out / role), "content": "{{ results | to_json }}"}
            steps.append({"ansible.builtin.copy": write, "vars": {"results": templated}})
            # the copy runs on the Python that runs ansible-playbook, as in ansible/inventory
            given = {
                "ansible_python_interpreter": "{{ ansible_playbook_python }}",
                "device_role": role,
                "debian_version": {"content": base64.b64encode(b"forky/sid\n").decode()},
            }
            plays.append({"hosts": "localhost", "gather_facts": False, "vars": given, "tasks": steps})
        run = run_playbook(plays)
        assert run.returncode == 0, run.stdout + run.stderr
        return {(role, key): value for role in ROLES for key, value in json.loads((out / role).read_text()).items()}


def problems(results):
    """Every way the results differ from the role table."""
    found = []

    def expect(role, what, got, wanted):
        if got != wanted:
            found.append(f"{role}: {what}: {got!r}, not {wanted!r}")

    for role in ROLES:
        dev_server = role == "dev-server"
        upgrades = results[role, "upgrades"][0]["content"]
        prefix = "Unattended-Upgrade::"
        set_lines = (line.removeprefix(prefix).rstrip(";") for line in upgrades.splitlines() if line.startswith(prefix))
        options = dict(line.split(" ", 1) for line in set_lines if " " in line)
        expect(role, "reboot", options.get("Automatic-Reboot"), '"true"' if dev_server else '"false"')
        expect(role, "reboot time", options.get("Automatic-Reboot-Time"), '"04:30"' if dev_server else None)
        expect(role, "reboot with users", options.get("Automatic-Reboot-WithUsers"), '"true"' if dev_server else None)
        expect(role, "AC power only", options.get("OnlyOnACPower"), '"true"' if role == "laptop" else '"false"')
        for service in ("docker", "postgres"):
            for args in results[role, service]:
                expect(role, f"{args['name']} enabled", args["enabled"], dev_server)
                expect(role, f"{args['name']} state", args.get("state"), "started" if dev_server else None)
        expect(role, "sleep targets", [a["masked"] for a in results[role, "sleep"]], [dev_server] * 5)
        spared = AVOID + ("|dockerd|containerd|k3s|k3s-server|k3s-agent" if dev_server else "")
        units = [f"/etc/systemd/system/apt-daily{n}.service.d/50-dotfiles-any-power.conf" for n in ("", "-upgrade")]
        dropins = [(a["dest"], a["content"].split("\n", 1)[1]) for a in results[role, "dropin"]]
        reset = [(unit, "[Unit]\nConditionACPower=\n") for unit in units]
        expect(role, "AC power drop-ins", dropins, [] if role == "laptop" else reset)
        removed = [(a["path"], a["state"]) for a in results[role, "no_dropin"]]
        expect(role, "drop-ins removed", removed, [(unit, "absent") for unit in units] if role == "laptop" else [])
        line = f'EARLYOOM_ARGS="-r 0 --avoid (^|/)({spared})$"\n'
        expect(role, "earlyoom", results[role, "earlyoom"][0]["content"], line)
    expect("laptop", "the whole unattended-upgrades file", results["laptop", "upgrades"][0]["content"], LAPTOP_UPGRADES)
    return found


def broken(tasks, key, old, new):
    """`tasks` with `old` replaced by `new` in the arguments or variables of one of them."""
    text = json.dumps(tasks[key])
    assert old in text, f"{key}: no {old!r} to break"
    return dict(tasks, **{key: tuple(json.loads(text.replace(old, new)))})


def recording(node):
    """The tasks, each one replaced by a debug that names it: the blocks keep their `when`, the tasks lose theirs."""
    found = []
    for task in node:
        if "block" in task:
            found.append({"block": recording(task["block"]), "when": task.get("when", True)})
        else:
            found.append({"ansible.builtin.debug": {"msg": "ran: " + task["name"]}})
    return found


def desktop_role(tasks, selected, gui, desktop):
    """(the apt packages of the desktop role, the names of its tasks that a machine reaches), as Ansible has them."""
    packages = find(tasks, "Apt desktop packages")
    given = {
        "gui": gui,
        "desktop": desktop,
        "headless_apps": yaml.safe_load((ROOT / "ansible/vars/main.yml").read_text())["headless_apps"],
        "selected_apps": selected,
        "ansible_facts": {"distribution_release": "forky"},
    }
    apt = {
        "ansible.builtin.debug": {"msg": "apt: {{ names | to_json }}"},
        "vars": {**packages["vars"], "names": packages["ansible.builtin.apt"]["name"]},
    }
    steps = [apt, *recording(tasks)]
    run = run_playbook([{"hosts": "localhost", "gather_facts": False, "vars": given, "tasks": steps}])
    assert run.returncode == 0, run.stdout + run.stderr
    messages = [json.loads(m) for m in re.findall(r'"msg": (".*")$', run.stdout, re.M)]
    (names,) = [json.loads(m.removeprefix("apt: ")) for m in messages if m.startswith("apt: ")]
    return names, {m.removeprefix("ran: ") for m in messages if m.startswith("ran: ")}


class Headless(unittest.TestCase):
    """The desktop role on a machine without a GUI installs its headless apps' packages and nothing of a session."""

    def setUp(self):
        self.tasks = yaml.safe_load((ROOT / "ansible/roles/desktop/tasks/main.yml").read_text())
        self.selected = yaml.safe_load((ROOT / "ansible/vars/main.yml").read_text())["selected_apps"]

    def problems(self, tasks, selected):
        found = []
        names, ran = desktop_role(tasks, selected, False, ["brave", "kitty"])
        if names != ["brave-browser"]:
            found.append(f"without a GUI: packages {names}")
        if ran != {"Brave repo", "Apt desktop packages", "Apps downloaded one by one"}:
            found.append(f"without a GUI: tasks {sorted(ran)}")
        names, ran = desktop_role(tasks, selected, True, ["brave"])
        if names != ["brave-browser", "vainfo"]:
            found.append(f"with a GUI: packages {names}")
        if not {"PDF viewer", "Brave policies", "Trixie-security source"} <= ran:
            found.append(f"with a GUI: tasks {sorted(ran)}")
        return found

    def test_the_headless_path(self):
        self.assertEqual(self.problems(self.tasks, self.selected), [])

    def test_each_check_can_fail(self):
        for where, old, new, noticed in [
            (
                "tasks",
                '"name": "Desktop session", "when": "gui | bool"',
                '"name": "Desktop session"',
                "without a GUI: tasks",
            ),
            ("tasks", "if gui | bool else []", "if true else []", "without a GUI: packages"),
            ("tasks", "if gui | bool else []", "if false else []", "with a GUI: packages"),
            ("selected", "if gui | bool else", "if true else", "without a GUI: packages"),
        ]:
            with self.subTest(new=new):
                text = json.dumps(self.tasks if where == "tasks" else self.selected)
                self.assertIn(old, text)
                broken_value = json.loads(text.replace(old, new))
                tasks = broken_value if where == "tasks" else self.tasks
                selected = broken_value if where == "selected" else self.selected
                found = self.problems(tasks, selected)
                self.assertTrue(any(line.startswith(noticed) for line in found), found)


class Roles(unittest.TestCase):
    def test_the_table_holds(self):
        self.assertEqual(problems(render(load_tasks())), [])

    def test_each_check_can_fail(self):
        tasks = load_tasks()
        whole = render(tasks)
        for key, old, new, noticed in [
            ("upgrades", "== 'dev-server'", "== 'x'", "dev-server: reboot"),
            ("upgrades", "== 'laptop'", "!= 'dev-server'", "desktop: AC power only"),
            ("earlyoom", "== 'dev-server'", "== 'x'", "dev-server: earlyoom"),
            ("sleep", "== 'dev-server'", "== 'x'", "dev-server: sleep targets"),
            ("docker", "== 'dev-server'", "!= 'laptop'", "desktop: docker.service enabled"),
            ("dropin", "!= 'laptop'", "== 'dev-server'", "desktop: AC power drop-ins"),
            ("dropin", "!= 'laptop'", "!= 'x'", "laptop: AC power drop-ins"),
            ("dropin", "ConditionACPower=", "ConditionACPower=true", "desktop: AC power drop-ins"),
            ("no_dropin", "== 'laptop'", "== 'x'", "laptop: drop-ins removed"),
            ("no_dropin", "== 'laptop'", "!= 'x'", "desktop: drop-ins removed"),
            ("postgres", "== 'dev-server'", "== 'x'", "dev-server: postgresql enabled"),
        ]:
            with self.subTest(key=key, old=old):
                found = problems(whole | render({key: broken(tasks, key, old, new)[key]}))
                self.assertTrue(any(line.startswith(noticed) for line in found), found)

    def test_systemd_reloads_only_after_a_drop_in_changed(self):
        base = ROOT / "ansible/roles/base/tasks/main.yml"
        task = find(yaml.safe_load(base.read_text()), "Reload systemd after an AC power change")
        for on, off, reloads in [(True, False, True), (False, True, True), (False, False, False)]:
            with self.subTest(on=on, off=off):
                step = {"name": "reload", "ansible.builtin.debug": {"msg": "reload"}, "when": task["when"]}
                given = {"any_power_on": {"changed": on}, "any_power_off": {"changed": off}}
                run = run_playbook([{"hosts": "localhost", "gather_facts": False, "vars": given, "tasks": [step]}])
                self.assertEqual(run.returncode, 0, run.stdout + run.stderr)
                self.assertEqual('"msg": "reload"' in run.stdout, reloads, run.stdout)

    def test_a_missing_or_unknown_choice_stops_the_play(self):
        args = load_tasks()["assert"][0]
        step = {"ansible.builtin.assert": args}
        lists = {"devops": [], "runtimes": [], "desktop": [], "extras": []}
        whole = {"device_role": "laptop", "gui": False, "hidpi": False, **lists}
        cases = [({**whole, "device_role": role}, True) for role in ROLES]
        cases += [({**whole, "device_role": role}, False) for role in ("nas", "server")]
        cases += [({k: v for k, v in whole.items() if k != missing}, False) for missing in whole]
        # vars/main.yml gives none of them, or the play would never see one missing
        self.assertEqual(whole.keys() & yaml.safe_load((ROOT / "ansible/vars/main.yml").read_text()).keys(), set())
        for given, passes in cases:
            with self.subTest(given=given):
                run = run_playbook([{"hosts": "localhost", "gather_facts": False, "vars": given, "tasks": [step]}])
                self.assertEqual(run.returncode == 0, passes, run.stdout + run.stderr)
                if not passes:
                    self.assertIn("device_role must be laptop, desktop or dev-server", run.stdout)


if __name__ == "__main__":
    unittest.main()
