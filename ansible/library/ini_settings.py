#!/usr/bin/python
# Many INI settings, one call per file (#485): community.general.ini_file costs a Python process per key, which was
# about 300 processes and two minutes of a run. The edit of each setting is ini_file's (state=present, exclusive,
# commented-out keys reused; or state=absent), applied in order, so the file comes out as ini_file would leave it:
# scripts/test_ini_settings.py compares the two.
from __future__ import annotations

import os
import re
import tempfile

from ansible.module_utils.basic import AnsibleModule

DOCUMENTATION = r"""
module: ini_settings
short_description: Set several options of one INI file in one call
description:
  - Applies each setting in order as community.general.ini_file would, then writes the file once, if it changed.
  - Options that are not listed stay as they are.
options:
  path:
    description: The INI file; created, with its directory, when a setting has to be added.
    type: path
    required: true
  settings:
    description: The settings, applied in order; of two with the same section and option the last wins.
    type: list
    elements: dict
    required: true
    suboptions:
      section:
        description: Section name.
        type: str
        required: true
      option:
        description: Option name.
        type: str
        required: true
      value:
        description: The value, needed when O(settings[].state=present).
        type: str
      state:
        description: Whether the option is set or removed.
        type: str
        choices: [absent, present]
        default: present
  no_extra_spaces:
    description: Write C(option=value), without spaces around the C(=).
    type: bool
    default: false
extends_documentation_fragment:
  - ansible.builtin.files
attributes:
  check_mode:
    support: full
  diff_mode:
    support: full
author:
  - dotfiles
"""

EXAMPLES = r"""
- name: LXQt's theme
  ini_settings:
    path: "{{ home }}/.config/lxqt/lxqt.conf"
    settings:
      - { section: General, option: theme, value: dark }
      - { section: Environment, option: GDK_SCALE, state: absent }
    no_extra_spaces: true
    mode: "0644"
"""

BLANK_OR_COMMENT = re.compile(r"^[ \t]*([#;].*)?$")


def match_option(option, line):
    """An active or commented-out `option` line; groups comment, sep and value."""
    return re.match(rf"[ \t]*(?P<comment>[#;]?)[ \t]*{re.escape(option)}[ \t]*(?P<sep>=|$)[ \t]*(?P<value>.*)", line)


def find_section(lines, section):
    """(start, end) of the first section of that name, its header included, or None."""
    header = re.compile(rf"^\[\s*{re.escape(section.strip())}\s*]")
    for start, line in enumerate(lines):
        if header.match(line):
            end = start + 1
            while end < len(lines) and not lines[end].startswith("["):
                end += 1
            return start, end
    return None


def set_option(body, option, value, sep):
    """A section's lines (header first) with `option` set to `value` once."""
    body = list(body)
    wanted = f"{option}{sep}{value}\n"
    matches = [(i, m) for i, line in enumerate(body) if (m := match_option(option, line))]
    # A comment without "=" is prose that happens to name the option: it stays.
    usable = [i for i, m in matches if not (m["comment"] and not m["sep"])]
    # The line that already holds the value, commented out or not, else the first of the option.
    keep = next((i for i, m in matches if m["value"] == value), usable[0] if usable else None)
    if keep is None:
        last = next(i for i in range(len(body), 0, -1) if not BLANK_OR_COMMENT.match(body[i - 1]))
        body.insert(last, wanted)
        return body
    body[keep] = wanted
    return [line for i, line in enumerate(body) if i == keep or i not in usable]


def apply(lines, setting, sep):
    """(lines, changed) after one setting; `lines` keep their newlines."""
    before = lines
    lines = list(lines) or ["\n"]
    fixed_newline = not lines[-1].endswith("\n")
    if fixed_newline:
        lines[-1] += "\n"

    section, option = setting["section"], setting["option"]
    absent = setting.get("state") == "absent"
    span = find_section(lines, section)
    if span is None:
        if not absent:
            lines += [f"[{section}]\n", f"{option}{sep}{setting['value']}\n"]
    else:
        start, end = span
        body = lines[start:end]
        if absent:
            body = [line for line in body if not ((m := match_option(option, line)) and not m["comment"])]
        else:
            body = set_option(body, option, setting["value"], sep)
        lines[start:end] = body

    # An empty file that gains nothing is not a change.
    changed = fixed_newline or (lines != before and lines != ["\n"])
    return lines, changed


def ini_settings(module, path, settings, no_extra_spaces):
    """(changed, changed settings' labels, before, after); writes unless in check mode."""
    lines = []
    if os.path.exists(path):
        with open(path, encoding="utf-8-sig") as f:
            lines = f.readlines()
    before = "".join(lines)

    sep = "=" if no_extra_spaces else " = "
    labels = []
    for setting in settings:
        lines, changed = apply(lines, setting, sep)
        if changed:
            labels.append(f"[{setting['section']}] {setting['option']}")
    after = "".join(lines)
    changed = bool(labels) and after != before

    if changed and not module.check_mode:
        os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
        fd, tmp = tempfile.mkstemp(dir=module.tmpdir)
        with os.fdopen(fd, "wb") as f:
            f.write(after.encode("utf-8"))
        module.atomic_move(tmp, os.path.abspath(path))
    if not changed:
        labels, after = [], before
    return changed, labels, before, after


def main():
    module = AnsibleModule(
        argument_spec=dict(
            path=dict(type="path", required=True),
            settings=dict(
                type="list",
                elements="dict",
                required=True,
                options=dict(
                    section=dict(type="str", required=True),
                    option=dict(type="str", required=True),
                    value=dict(type="str"),
                    state=dict(type="str", default="present", choices=["absent", "present"]),
                ),
                required_if=[("state", "present", ["value"])],
            ),
            no_extra_spaces=dict(type="bool", default=False),
        ),
        add_file_common_args=True,
        supports_check_mode=True,
    )
    path, settings = module.params["path"], module.params["settings"]
    for setting in settings:
        for key in ("section", "option", "value"):
            text = setting[key]
            if text is not None and ("\n" in text or "\r" in text or (key != "value" and not text.strip())):
                module.fail_json(msg=f"{key} must be one non-empty line: {text!r}")

    changed, labels, before, after = ini_settings(module, path, settings, module.params["no_extra_spaces"])
    if not module.check_mode and os.path.exists(path):
        changed = module.set_fs_attributes_if_different(module.load_file_common_arguments(module.params), changed)

    diff = {}
    if module._diff:
        diff = dict(before=before, after=after, before_header=path, after_header=path)
    module.exit_json(changed=changed, changed_settings=labels, diff=diff, path=path)


if __name__ == "__main__":
    main()
