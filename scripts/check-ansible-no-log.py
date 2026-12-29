#!/usr/bin/env python3
"""check-ansible-no-log.py [root]: no task under ansible/ can write the GitHub token to the system journal.

An Ansible module logs its arguments to syslog, so a task that holds `github_api_headers`, `GITHUB_TOKEN` or the whole
gathered environment needs `no_log: true`, its own or inherited from its blocks or play. The parsed YAML is read, so
comments don't count.

Errors whatever the no_log is:
- the token in `raw`, `script` or `reboot`, or beside an `environment:`, its own or inherited, which may name it
  through a variable: Ansible puts those in the command line it gives sudo, which logs it;
- a place where it can't be followed: a play outside its tasks; include_*, import_*, set_fact, set_stats and add_host,
  where it travels under another name or to tasks that inherit nothing; any other YAML than the one definition in
  ansible/vars/main.yml; and any file that isn't YAML;
- no task with the token at all.

Not checked:
- a later use of a token task's registered result: read only its `.json`. ansible-core before 2.21, or with
  inject_invocation on, keeps the request in it, headers included;
- a dump of all variables (`vars`, `hostvars[host]`), which holds the gathered environment too.

Errors name files, tasks and keys, never values.
"""

import re
import sys
from pathlib import Path

import yaml

# The same safe loader in C, where PyYAML has it: several times faster.
LOADER = getattr(yaml, "CSafeLoader", yaml.SafeLoader)
TOKENS = ("github_api_headers", "GITHUB_TOKEN")
# The gathered environment as a whole, or all the facts, which hold it. Another fact, or one variable of the environment
# (`.SUDO_USER`, `['HOME']`), is no mention. `ansible_facts` may itself be a key: hostvars[host]['ansible_facts'].
ENVIRONMENT = re.compile(
    r"""
    (?: ansible_env\b | ansible_facts\b (?:['"]\s*\])?+ (?: \.env\b | \[\s*['"]env['"]\s*\] ) )
        (?! \.[A-Z_] | \[\s*['"][A-Z_] )
    | ansible_facts\b (?:['"]\s*\])?+ (?! \.(?!\w+\s*\()\w | \[\s*['"] )
    """,
    re.VERBOSE,
)
DEFINITION = (Path("vars/main.yml"), "github_api_headers")
SECTIONS = ("block", "rescue", "always")
PLAY_TASKS = ("tasks", "pre_tasks", "post_tasks", "handlers")
PREFIXES = ("", "ansible.builtin.", "ansible.legacy.")
INCLUDES = ("include_tasks", "include_role", "import_tasks", "import_role", "import_playbook")
FORWARDING = {prefix + name for prefix in PREFIXES for name in (*INCLUDES, "set_fact", "set_stats", "add_host")}
COMMAND_LINE = {prefix + name for prefix in PREFIXES for name in ("raw", "script", "reboot")}


def mentions(value):
    """Whether a token's name is in any string of `value`, keys included."""
    if isinstance(value, str):
        return any(token in value for token in TOKENS) or bool(ENVIRONMENT.search(value))
    if isinstance(value, dict):
        return any(mentions(key) or mentions(item) for key, item in value.items())
    if isinstance(value, list):
        return any(mentions(item) for item in value)
    return False


def runs(task, modules):
    """Which of `modules` the task runs, or None."""
    names = list(task)
    for key in ("action", "local_action"):
        action = task.get(key)
        if isinstance(action, dict):
            action = action.get("module")
        if isinstance(action, str) and action.split():
            names.append(action.split()[0])
    return next((name for name in names if name in modules), None)


class Check:
    def __init__(self):
        self.errors = []
        self.holders = 0

    def tasks(self, path, tasks, no_log, held, environment):
        """A list of tasks under an inherited `no_log`; `held` when a block around them holds the token, `environment`
        when a block or play around them sets one."""
        if tasks is None:
            return
        if not isinstance(tasks, list):
            if held or mentions(tasks):
                self.errors.append(f"{path}: the token is in a task list that isn't a list")
            return
        for number, task in enumerate(tasks, 1):
            if not isinstance(task, dict):
                if held or mentions(task):
                    self.errors.append(f"{path}: the token is in task #{number}, which isn't a mapping")
                continue
            name = f'task "{task["name"]}"' if "name" in task else f"unnamed task #{number}"
            effective = task.get("no_log", no_log)
            own = {key: value for key, value in task.items() if key not in SECTIONS}
            holds = held or mentions(own)
            sets = environment or "environment" in task
            if sets and (mentions(own) or (holds and "block" not in task)):
                self.errors.append(f"{path}: {name}: holds the token under an `environment`, which sudo logs")
            if "block" in task:
                for section in SECTIONS:
                    self.tasks(path, task.get(section), effective, holds, sets)
            elif holds or mentions(task):
                self.holders += 1
                forwards = runs(task, FORWARDING)
                command = runs(task, COMMAND_LINE)
                if forwards:
                    self.errors.append(f"{path}: {name}: {forwards} passes the token on, where it can't be followed")
                elif command:
                    self.errors.append(f"{path}: {name}: {command} has the token in a command that sudo logs")
                elif effective is not True:
                    self.errors.append(f"{path}: {name}: holds the token without `no_log: true`")

    def plays(self, path, plays):
        for number, play in enumerate(plays, 1):
            if not isinstance(play, dict):
                if mentions(play):
                    self.errors.append(f"{path}: the token is in play #{number}, which isn't a mapping")
                continue
            for key, value in play.items():
                if key not in PLAY_TASKS and (mentions(key) or mentions(value)):
                    name = f'play "{play["name"]}"' if "name" in play else f"play #{number}"
                    self.errors.append(f"{path}: {name}: the token is in `{key}`, outside the play's tasks")
            for key in PLAY_TASKS:
                self.tasks(path, play.get(key), play.get("no_log"), False, "environment" in play)

    def document(self, path, relative, data):
        if isinstance(data, list):
            if {"tasks", "handlers"} & set(relative.parts[:-1]):
                self.tasks(path, data, None, False, False)
                return
            keys = {key for item in data if isinstance(item, dict) for key in item}
            if keys & {"hosts", "import_playbook", "ansible.builtin.import_playbook"}:
                self.plays(path, data)
                return
        if isinstance(data, dict):
            for key, value in data.items():
                if (relative, key) != DEFINITION and (mentions(key) or mentions(value)):
                    self.errors.append(f"{path}: the token is in `{key}`, outside a task")
        elif mentions(data):
            self.errors.append(f"{path}: the token is in a list that is neither tasks nor plays")

    def file(self, path, relative):
        if path.suffix not in (".yml", ".yaml"):
            if mentions(path.read_text(encoding="utf-8", errors="replace")):
                self.errors.append(f"{path}: the token is in a file that isn't YAML, where it can't be followed")
            return
        try:
            documents = list(yaml.load_all(path.read_text(encoding="utf-8"), Loader=LOADER))
        except (yaml.YAMLError, UnicodeDecodeError) as error:
            # The line only: the parser's message quotes the file.
            mark = getattr(error, "problem_mark", None)
            self.errors.append(f"{path}{f':{mark.line + 1}' if mark else ''}: cannot read this YAML")
            return
        for data in documents:
            self.document(path, relative, data)


def main():
    root = Path(sys.argv[1] if len(sys.argv) > 1 else ".")
    ansible = root / "ansible"
    check = Check()
    for path in sorted(ansible.rglob("*")):
        relative = path.relative_to(ansible)
        # ansible-lint's cache. Matched inside the tree: the checkout may itself sit under a hidden directory.
        if relative.parts[0] == ".ansible":
            continue
        if path.is_symlink() and path.is_dir():
            check.errors.append(f"{path}: a linked directory is not followed")
        elif path.is_file():
            check.file(path, relative)
    if not check.holders:
        check.errors.append(f"{ansible}: no task holds the token: the check no longer finds what it guards")
    for error in check.errors:
        print(error, file=sys.stderr)
    return 1 if check.errors else 0


if __name__ == "__main__":
    sys.exit(main())
