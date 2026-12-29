"""The permission rules of the rendered settings.json (make test/ask-rules; python3 -I scripts/test_ask_rules.py).

Claude Code matches an anchored rule against each simple command of a compound one: `*` is any text, the rest is
literal, and a trailing ` *` is optional. The commands below are single simple commands.
"""

import json
import pathlib
import re
import subprocess
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent


def rendered_settings():
    with tempfile.TemporaryDirectory() as d:
        cmd = ["chezmoi", "--source", str(ROOT / "home"), "--config", str(ROOT / "ci/chezmoi.toml")]
        cmd += ["--persistent-state", f"{d}/state.boltdb", "execute-template"]
        text = (ROOT / "home/dot_claude/settings.json.tmpl").read_text()
        out = subprocess.run(cmd, input=text, capture_output=True, text=True, check=True).stdout
    return json.loads(out)


def rule_re(rule):
    m = re.fullmatch(r"Bash\((.*)\)", rule, re.S)
    assert m, f"not a Bash rule: {rule}"
    pat, tail = m[1], ""
    if pat.endswith(" *"):
        pat, tail = pat[:-2], "(?: .*)?"
    return re.compile(".*".join(map(re.escape, pat.split("*"))) + tail, re.S)


ASKS = """
tea pulls merge 5
rtk tea pulls merge 5 --style rebase
tea api -X POST repos/o/r/pulls/5/merge -f Do=rebase
rtk tea api -X POST repos/o/r/pulls/5/merge
gh pr merge 5 --rebase
rtk gh pr merge 5
glab mr merge 5
rtk glab mr merge 5 --yes
glab mr accept 5
rtk glab mr accept 5
glab api -X PUT projects/:id/merge_requests/5/merge
rtk glab api -X PUT projects/:id/merge_requests/5/merge
glab mr create --fill --auto-merge
rtk glab mr create --auto-merge
git push --no-verify
git push -u origin 12-fix --no-verify
git push --no-verif origin 12-fix
rtk git push --no-verify
git -C /srv/repo push --no-verify
rtk git -C /srv/repo push origin 12-fix --no-verify
git -c push.default=current push --no-verify --tags
git --git-dir=/srv/repo/.git push --no-verify
rtk git -c push.default=current push --no-verify
rtk proxy git push --no-verify origin v2
rtk proxy git -C /srv/repo push --no-verify
mise exec -- git push --no-verify
git worktree remove --force .claude/worktrees/12-fix
git worktree remove .claude/worktrees/12-fix --force
git worktree remove -f .claude/worktrees/12-fix
git worktree remove .claude/worktrees/12-fix -ff
git worktree remove --forc .claude/worktrees/12-fix
rtk git worktree remove --force .claude/worktrees/12-fix
rtk git worktree remove -f .claude/worktrees/12-fix
git -C /srv/repo worktree remove --force .claude/worktrees/12-fix
git -C /srv/repo worktree remove .claude/worktrees/12-fix -f
rtk git -C /srv/repo worktree remove -f .claude/worktrees/12-fix
rtk git -C /srv/repo worktree remove --force .claude/worktrees/12-fix
make deploy
make deploy/chart chart=app confirm=yes
rtk make deploy
new-project tool
"""

# reads, local tags, previews and the hook's own job: none of these may prompt
FREE = """
git tag
git tag -l
git tag --list 'v*' --sort=-v:refname
git tag -a v1.4.0 -m notes
rtk git tag -l
mise exec -- git tag
git -C /srv/repo for-each-ref refs/tags
git push origin v1.4.0
git push --tags
git push -u origin 12-fix
git worktree list
git worktree remove .claude/worktrees/12-fix
rtk git worktree remove .claude/worktrees/12-fix
git -C /srv/repo worktree remove .claude/worktrees/12-fix
grep -rn "git push --tags refs/tags" .
git -C /srv/repo push -u origin 12-fix
rtk proxy git log --oneline
mise exec -- git push -u origin 12-fix
grep -rn "git worktree remove --force" docs
echo "git push --no-verify"
make release version=1.4.0 summary="Faster lookups"
rtk make release version=1.4.0 summary="Faster lookups"
glab api --hostname gitlab.example.invalid projects/:id
glab api projects/:id/merge_requests/5
glab mr view 5
tea api repos/o/r/pulls?state=closed
tea api repos/o/r/pulls/5
rtk tea api repos/o/r/pulls/5/commits
"""


class Rules(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.settings = rendered_settings()
        cls.ask = cls.settings["permissions"]["ask"]

    def hits(self, command):
        return [r for r in self.ask if rule_re(r).fullmatch(command)]

    def test_asks(self):
        for command in ASKS.strip().splitlines():
            with self.subTest(command):
                self.assertTrue(self.hits(command), "no ask rule matches")

    def test_free(self):
        for command in FREE.strip().splitlines():
            with self.subTest(command):
                self.assertEqual(self.hits(command), [])

    def test_every_ask_rule_is_needed(self):
        for rule in self.ask:
            with self.subTest(rule):
                self.assertTrue(any(rule_re(rule).fullmatch(c) for c in ASKS.strip().splitlines()), "no case")

    def test_no_rule_starts_with_a_star(self):
        for kind, rules in self.settings["permissions"].items():
            for rule in rules:
                with self.subTest(f"{kind} {rule}"):
                    self.assertFalse(rule.startswith("Bash(*"))

    def test_no_hook_rewrites_a_command(self):
        commands = [h["command"] for es in self.settings["hooks"].values() for e in es for h in e["hooks"]]
        self.assertTrue(commands)
        self.assertEqual([c for c in commands if "rtk" in c], [])

    def test_matcher(self):
        self.assertTrue(rule_re("Bash(git tag *)").fullmatch("git tag"))
        self.assertFalse(rule_re("Bash(git tag *)").fullmatch("git tagx"))
        self.assertTrue(rule_re("Bash(git -* push*--no-v*)").fullmatch("git -C /x push a --no-verify"))
        self.assertFalse(rule_re("Bash(git push*)").fullmatch('grep "git push"'))


if __name__ == "__main__":
    unittest.main()
