#!/usr/bin/env python3
"""check-labwc-keys.py [root] [rc.xml.all.gz]: the cheat sheet's labwc keys are complete.

- Every <keybind> in home/dot_config/labwc/rc.xml.tmpl has a `<!-- label: ... -->` line right above it. The template is
  read, not the rendered file, so both sides of every version branch are covered.
- The built-in keys listed in home/dot_config/nvim/labwc-default-keys.tsv (shown where rc.xml says <default />) are
  the ones labwc's documentation binds, where that documentation is installed (not in CI).
"""

import gzip
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

TEMPLATE = "home/dot_config/labwc/rc.xml.tmpl"
DEFAULTS = "home/dot_config/nvim/labwc-default-keys.tsv"
DOC = "/usr/share/doc/labwc/rc.xml.all.gz"
LABEL = re.compile(r"^\s*<!-- label: (.*\S) -->\s*$")
KEYBIND = re.compile(r'^\s*<keybind key="[^"]+">')


def check_labels(path):
    errors, count, label = [], 0, None
    for n, line in enumerate(path.read_text().split("\n"), 1):
        found = LABEL.match(line)
        if label is not None and "<keybind" not in line:
            errors.append(f"{path}:{label}: label without a <keybind> on the next line")
        if "<keybind" in line:
            count += 1
            if not KEYBIND.match(line) or line.count("<keybind") > 1:
                errors.append(f'{path}:{n}: cannot read this line: one `<keybind key="...">`, at its start')
            if label is None:
                errors.append(f"{path}:{n}: <keybind> without a `<!-- label: ... -->` line right above it")
        label = None
        if found:
            label = n
            if "--" in found[1] or "<" in found[1] or "&" in found[1]:
                errors.append(f"{path}:{n}: a label holds no `--` (not allowed in an XML comment), `<` or `&`")
        elif "<!-- label" in line:
            errors.append(f"{path}:{n}: cannot read this label (expected `<!-- label: text -->`)")
    if label is not None:
        errors.append(f"{path}:{label}: label without a <keybind> on the next line")
    if not count:
        errors.append(f"{path}: no <keybind> found")
    return errors


def check_defaults(path, doc):
    listed, errors = [], []
    for n, line in enumerate(path.read_text().splitlines(), 1):
        fields = line.split("\t")
        if len(fields) != 2 or not all(f.strip() for f in fields):
            errors.append(f"{path}:{n}: expected `key<TAB>description`")
        elif fields[0] in listed:
            errors.append(f"{path}:{n}: {fields[0]} listed twice")
        else:
            listed.append(fields[0])
    if not listed:
        errors.append(f"{path}: no keys")
    if not doc.exists():
        print(f"check-labwc-keys: {doc} is not installed: built-in keys not compared with labwc's")
        return errors
    try:
        root = ET.fromstring(gzip.decompress(doc.read_bytes()))
        # comments are dropped by the parser, so the file's commented-out examples don't count
        documented = [k.attrib["key"] for k in root.findall("keyboard/keybind")]
    except (OSError, EOFError, ET.ParseError, KeyError) as e:
        return [*errors, f"{doc}: cannot read: {e}"]
    if not documented:
        return [*errors, f"{doc}: no <keyboard><keybind> found"]
    errors += [
        f"{path}: {k} is one of labwc's default keys ({doc}) and is not listed" for k in documented if k not in listed
    ]
    errors += [f"{path}: {k} is not one of labwc's default keys ({doc})" for k in listed if k not in documented]
    return errors


def main():
    root = Path(sys.argv[1] if len(sys.argv) > 1 else ".")
    doc = Path(sys.argv[2] if len(sys.argv) > 2 else DOC)
    errors = []
    for check, args in ((check_labels, [root / TEMPLATE]), (check_defaults, [root / DEFAULTS, doc])):
        try:
            errors += check(*args)
        except OSError as e:
            errors.append(str(e))
    for e in errors:
        print(f"check-labwc-keys: {e}", file=sys.stderr)
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
