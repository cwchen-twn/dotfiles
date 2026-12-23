"""Unit tests for the pure text functions of devflow. scripts/check-devflow.sh runs them
(python3 -I scripts/test_devflow.py).
"""

import contextlib
import importlib.machinery
import importlib.util
import io
import pathlib
import unittest

path = pathlib.Path(__file__).resolve().parent.parent / "home/dot_local/bin/executable_devflow"
loader = importlib.machinery.SourceFileLoader("devflow", str(path))
spec = importlib.util.spec_from_loader("devflow", loader)
devflow = importlib.util.module_from_spec(spec)
loader.exec_module(devflow)


class ReplaceSection(unittest.TestCase):
    def test_replaces_the_section_and_keeps_the_rest(self):
        body = "## A\n\none\n\n## Lessons\n\nold\n\n## C\n\nthree\n"
        self.assertEqual(
            devflow.replace_section(body, "Lessons", "new\nlines"),
            "## A\n\none\n\n## Lessons\n\nnew\nlines\n\n## C\n\nthree\n",
        )

    def test_heading_at_the_end_of_the_file(self):
        head = "## A\n\none\n\n## Lessons"
        self.assertEqual(devflow.replace_section(head + "\n", "Lessons", "x"), head + "\n\nx\n")
        self.assertEqual(devflow.replace_section(head, "Lessons", "x"), head + "\n\nx")

    def test_a_heading_that_is_a_prefix_of_another_is_not_matched(self):
        body = "## Lessons learned\n\nkeep\n\n## Lesson\n\nold\n"
        out = devflow.replace_section(body, "Lessons", "new")
        self.assertIn("## Lessons learned\n\nkeep\n", out)
        self.assertIn("## Lesson\n\nold\n", out)
        self.assertTrue(out.endswith("## Lessons\n\nnew\n"))

    def test_a_fenced_block_holding_a_heading_is_not_a_heading(self):
        body = "## A\n\n```md\n## Lessons\n\nfake\n```\n\n~~~\n## Lessons\n~~~\n\n## Lessons\n\nreal\n\n## Z\n\nz\n"
        out = devflow.replace_section(body, "Lessons", "new")
        self.assertIn("```md\n## Lessons\n\nfake\n```", out)
        self.assertIn("~~~\n## Lessons\n~~~", out)
        self.assertTrue(out.endswith("## Lessons\n\nnew\n\n## Z\n\nz\n"))
        self.assertNotIn("real", out)

    def test_a_missing_section_goes_before_reference_or_at_the_end(self):
        self.assertEqual(
            devflow.replace_section("## A\n\na\n\n## Reference\n\nr\n", "Lessons", "x"),
            "## A\n\na\n\n## Lessons\n\nx\n\n## Reference\n\nr\n",
        )
        self.assertEqual(devflow.replace_section("## A\n\na\n", "Lessons", "x"), "## A\n\na\n\n## Lessons\n\nx\n")
        self.assertEqual(devflow.replace_section("", "Lessons", "x"), "## Lessons\n\nx\n")

    def test_replacing_twice_changes_nothing_more(self):
        once = devflow.replace_section("## A\n\na\n\n## Lessons\n\nold\n", "Lessons", "new")
        self.assertEqual(devflow.replace_section(once, "Lessons", "new"), once)

    def test_a_level_one_heading_ends_a_section_but_a_level_three_does_not(self):
        body = "## A\n\nold\n\n### Sub\n\nsub\n\n# Top\n\ntop\n"
        out = devflow.replace_section(body, "A", "new")
        self.assertEqual(out, "## A\n\nnew\n\n# Top\n\ntop\n")

    def test_the_trailing_newline_state_is_kept(self):
        for tail in ("", "\n", "\n\n\n"):
            body = "## A\n\na\n\n## Z\n\nz" + tail
            out = devflow.replace_section(body, "A", "new")
            self.assertEqual(out, "## A\n\nnew\n\n## Z\n\nz" + tail)
            self.assertEqual(devflow.replace_section(out, "A", "new"), out)

    def test_a_replaced_last_section_keeps_the_newline_state(self):
        self.assertEqual(devflow.replace_section("## A\n\nold", "A", "n"), "## A\n\nn")
        self.assertEqual(devflow.replace_section("## A\n\nold\n", "A", "n"), "## A\n\nn\n")

    def test_an_append_keeps_every_byte_before_it(self):
        for body in ("## A\n\na", "## A\n\na\n", "## A\n\na\n\n\n", "## A\r\n\r\na\r\n", "x\n\n"):
            out = devflow.replace_section(body, "New", "t")
            self.assertTrue(out.startswith(body), repr(body))
            self.assertIn("## New\n\nt", out)
            self.assertEqual(out.endswith("\n"), body.endswith("\n"), repr(body))
            self.assertEqual(devflow.replace_section(out, "New", "t"), out)

    def test_a_reference_insert_keeps_the_text_around_it(self):
        body = "## A\n\na\n\n\n## Reference\n\nr"
        out = devflow.replace_section(body, "New", "t")
        self.assertTrue(out.startswith("## A\n\na\n\n\n## New\n\nt\n\n## Reference\n\nr"))
        self.assertTrue(out.endswith("## Reference\n\nr"))

    def test_other_sections_survive_byte_for_byte(self):
        before = "intro\r\n\r\n## Keep\r\n\r\ncrlf\r\n\r\n```md\r\n## Mid\r\n```\r\n\r\n"
        after = "## Lessons learned\n\n### Sub\n\nx\n\n\n## Z\n\nz\n\n"
        body = before + "## Mid\n\nold\n\n" + after
        out = devflow.replace_section(body, "Mid", "new")
        self.assertTrue(out.startswith(before + "## Mid\n\nnew\n\n"))
        self.assertTrue(out.endswith(after))

    def test_heading_count(self):
        self.assertEqual(devflow.heading_count("## A\n```\n## A\n```\n## A\n## AB\n", "A"), 2)

    def problem(self, text):
        return devflow.scan(text.split("\n"))[1]

    def test_scan_reports_what_it_cannot_follow(self):
        for text, want in (
            ("a\n```\nb", "an unclosed fenced block"),
            ("## A\n\n<!-- x\ny\n", "an unclosed HTML comment"),
            ("## A\n\nold\n\n ## B\n\nkeep\n", "an indented heading on line 5"),
            ("## A\n\n- ```sh\n  x\n  ```\n\n## B\n\n## C\n\n- ```sh\n  y\n  ```\n", "a fenced block that opens on"),
            ("1. ~~~\n   x\n   ~~~\n", "a fenced block that opens on"),
            ("## A\n\nTitle\n-----\n\nkeep\n", "an underlined heading"),
            ("Title\n===\n", "an underlined heading"),
            ("**Title**\n---\n", "an underlined heading"),
            ("#388 follow-up\n---\n", "an underlined heading"),
            ("1.5 times\n---\n", "an underlined heading"),
            ("## A\n\n<pre>\n## x\n</pre>\n", "a <pre> block"),
            ("<details>\n## x\n</details>\n", "right under an HTML line"),
            ("<details>\n```\nx\n```\n</details>\n", "right under an HTML line"),
            ("<details>\n<pre>x</pre>\n```\n\n## B\n\n```\n", "right under an HTML line"),
            ("## A\n\n<!-- example:\n## Old\n-->\n\n## B\n", "a heading inside an HTML comment on line 4"),
            ("## A\n\n- x\n  <!-- n\n## B\n\nkeep\n\n-->\n", "a heading inside an HTML comment on line 5"),
            ("<details>\n<!-- a\n\n## B\n\nkeep\n-->\n", "a heading inside an HTML comment on line 4"),
            ("<br>\n```\n\n## B\n\n```\n", "right under an HTML line"),
            ('<img src="x">\n## y\n', "right under an HTML line"),
            ("<b>Title</b>\n---\n", "right under an HTML line"),
        ):
            self.assertIn(want, self.problem(text) or "", repr(text))

    def test_scan_accepts_plain_structure(self):
        for text in (
            "a\n```\nb\n```\n",
            "a\n```\nb\n```",
            "a\n\n---\n\nb\n",
            "- item\n---\n",
            "***\n---\n",
            "## A\n---\n",
            "<pre>one line</pre>\n\n## A\n",
            "<https://e.com/x>\n## B\n",
            "<!-- a\nb\n-->\n---\n",
            "```\nx\n```\n---\n",
            "<details>\n<summary>s</summary>\n\n## A\n\n```\nx\n```\n\n</details>\n",
            "| a |\n|---|\n| b |\n",
            "- ```code``` inline\n",
            "```\n ## x\n- ```\nT\n---\n```\n",
            "<!-- one line -->\n## A\n",
            "text with `<!--` in it\n",
        ):
            self.assertIsNone(self.problem(text), repr(text))

    def test_a_pr_edit_never_drops_a_closing_or_filed_reference(self):
        def edit(body, text):
            return devflow.edited_body(body, "Lessons", text, "pr 1", pr=True)

        for ref in (
            "Closes #388",
            "Fix #1",
            "Closes: #1",
            "Closes a/b#1",
            "Fixed https://e.com/a/b/issues/1",
            "Closes #388 (step 3 of #300)",
            "- Closes #1, closes #2",
            "- Filed: a/b#1",
            "Filed: a/b#1, c/d#2",
            "- rework the lexer to\n  fix #12 in the parser",
            "1. parser\n    - closes #12",
            "- run `devflow\n  body` fixes #12 and `x`",
            "Filed: `a/b#1`",
            "Closes\n#12",
        ):
            body = f"## Lessons\n\nnone\n\n{ref}\n"
            with self.assertRaises(SystemExit, msg=repr(body)):
                edit(body, "- x")
            self.assertEqual(edit(body, f"- x\n\n{ref}"), body.replace("none", "- x"))
            elsewhere = f"{ref}\n\n{body}"  # still named above the first heading
            self.assertEqual(edit(elsewhere, "- x"), f"{ref}\n\n## Lessons\n\n- x\n")

    def test_text_around_a_kept_reference_may_change(self):
        for old, new in (
            ("Closes #1 (step 3 of #300)", "Closes #1 (step 4 of #300)"),
            ("- Closes #1", "Closes #1"),
            ("Closes #1", "Closes #1, closes #2"),
            ("- Fix #12 in the parser", "- fixes #12, reworded"),
            ("Filed: a/b#1", "Filed: a/b#1, c/d#2"),
            ("Filed: a/b#1\n- see x/y#9", "Filed: a/b#1\n- see nothing"),
            ("Filed: a/b#1 (step 3 of #300)\nCloses #5", "Filed: a/b#1\n\nCloses #5"),
            ("This needs a fix\n\n#12 tracks it", "done"),
        ):
            out = devflow.edited_body(f"## A\n\n{old}\n", "A", new, "pr 1", pr=True)
            self.assertEqual(out, f"## A\n\n{new}\n")
        self.assertEqual(devflow.edited_body("## A\n\nFix #1\n", "A", "b", "issue 1"), "## A\n\nb\n")

    def test_merge_and_attribution_lines_never_change(self):
        foot = "\n\nMerge: agent (agreed in plan)\n\n🤖 Generated with [Claude Code](u)\n"
        body = "## What\n\nw\n\n## Lessons\n\nnone" + foot
        self.assertEqual(devflow.edited_body(body, "Lessons", "- x" + foot, "pr 1"), body.replace("none", "- x"))
        self.assertEqual(devflow.edited_body(body, "What", "v", "pr 1"), body.replace("\nw\n", "\nv\n"))
        plan = "## Plan\n\ng\n\nMerge: ask (hooks)\n\n## Z\n"
        for b, head, text in (
            (body, "Lessons", "- x"),  # dropped
            (plan, "Plan", "g\n\nMerge: agent (x)"),  # changed
            (plan, "Plan", "g"),
            (plan, "Z", "Merge: agent (x)"),  # added
            ("", "Plan", "Merge: agent (x)"),
        ):
            with self.assertRaises(SystemExit):
                devflow.edited_body(b, head, text, "x 1")

    def test_a_heading_right_under_html_still_ends_the_section(self):
        for line in ("<https://e.com>", "<b>x</b>", "<pre>x</pre>", "<details>"):
            self.assertEqual(
                devflow.get_section(f"## Lessons\n\n- x\n{line}\n## Next\n\n- y\n", "Lessons"), f"- x\n{line}"
            )

    def test_get_section(self):
        body = "## A\n\na\n\n## Lessons\n\n- x\n\n## C\n"
        self.assertEqual(devflow.get_section(body, "Lessons"), "- x")
        self.assertIsNone(devflow.get_section(body, "Lesson"))


class DocsClass(unittest.TestCase):
    def test_accepted_paths(self):
        for path in ("README.md", "docs/a.md", "docs/a/b.md", "CHANGELOG.MD"):
            self.assertTrue(devflow.doc_path(path), path)

    def test_refused_paths(self):
        for path in (
            "home/README.md",
            "docs/img.png",
            "docs/CLAUDE.md",
            "AGENTS.md",
            "agents.local.md",
            "CLAUDE.local.md",
            "gemini.md",
            "RTK-notes.md",
            "home/private_dot_claude/CLAUDE.md",
            "exact_skills/x/SKILL.md",
            "docs/rules/shell.md",
            "docs/skills/x/SKILL.md",
            "docs/agents/implementer.md",
            "docs/hooks/x.md",
            "docs/.claude/x.md",
            "docs/exact_skills/x.md",
            "docs/dot_claude/x.md",
            "SKILL.md",
            "RULES.md",
            "docs/rules.MD",
            "docs/../x.md",
            "docs//x.md",
            "x.txt",
        ):
            self.assertFalse(devflow.doc_path(path), path)

    def test_a_doc_about_rules_by_name_only_is_fine(self):
        self.assertTrue(devflow.doc_path("docs/rules-of-thumb.md"))
        self.assertTrue(devflow.doc_path("docs/skills-guide.md"))

    def test_a_rename_is_judged_by_both_names(self):
        self.assertFalse(devflow.docs_only([{"filename": "docs/y.md", "previous_filename": "home/dot_claude/y.md"}]))
        self.assertTrue(devflow.docs_only([{"filename": "docs/y.md", "previous_filename": "docs/x.md"}]))
        self.assertFalse(devflow.docs_only([]))


class Renovate(unittest.TestCase):
    table = "| Package | Type | Update | Change |\n|---|---|---|---|\n| [a](u) | action | minor | x |\n"

    def test_reads_the_update_column(self):
        self.assertEqual(devflow.renovate_updates("intro\n\n" + self.table + "\n---\n"), ["minor"])

    def test_a_table_after_the_first_rule_does_not_count(self):
        self.assertEqual(devflow.renovate_updates("intro\n\n---\n\n" + self.table), [])

    def test_the_update_column_may_move(self):
        self.assertEqual(devflow.renovate_updates(self.table.replace("Type | Update", "Update | Type")), ["action"])


class RealRenovateBodies(unittest.TestCase):
    def body(self, name):
        import json

        return json.loads((path.parent.parent.parent.parent / "scripts/fixtures/devflow" / name).read_text())["body"]

    def test_the_captured_tables(self):
        self.assertEqual(devflow.renovate_updates(self.body("pull-renovate-27.json")), ["minor"])
        self.assertEqual(devflow.renovate_updates(self.body("pull-renovate-26.json")), ["patch"])

    def test_the_update_column_is_found_by_name(self):
        # stand-in: a header without Type
        table = "| Package | Update | Change |\n|---|---|---|\n| [a](u) | patch | x |\n| [b](u) | major | y |\n"
        self.assertEqual(devflow.renovate_updates("intro\n\n" + table), ["patch", "major"])

    def test_the_header_must_start_with_package(self):
        table = "| Type | Package | Update |\n|---|---|---|\n| a | b | patch |\n"
        self.assertEqual(devflow.renovate_updates(table), [])


class Lessons(unittest.TestCase):
    def test_items_join_continuation_lines_and_skip_comments_and_filed(self):
        sec = "<!-- c -->\n- First,\n  continued.\n- Second\nFiled: a/b#1"
        self.assertEqual(devflow.lesson_items(sec), [{"n": 1, "text": "First, continued."}, {"n": 2, "text": "Second"}])

    def test_none_is_an_empty_list(self):
        self.assertEqual(devflow.lesson_items("none"), [])

    def test_a_body_whose_section_ends_are_unclear_fails_loud(self):
        body = "## Lessons\n\n- one\n\n<pre>\n# cmd\n</pre>\n\n- two\n\n## Z\n"
        with self.assertRaises(SystemExit):
            devflow.lessons_section({"number": 1, "body": body})
        self.assertEqual(devflow.lessons_section({"number": 1, "body": "## Lessons\n\n- one\n"}), "- one")

    def test_prose_without_items_fails_loud(self):
        with self.assertRaises(SystemExit):
            devflow.lesson_items("some prose")

    def test_add_filed_appends_or_extends(self):
        self.assertEqual(devflow.add_filed("- x", ["a/b#1"]), "- x\n\nFiled: a/b#1")
        self.assertEqual(devflow.add_filed("- x\n\nFiled: a/b#1", ["a/b#1", "c/d#2"]), "- x\n\nFiled: a/b#1, c/d#2")


class NestedReferences(unittest.TestCase):
    def test_filed_takes_nested_paths_and_two_parts_as_before(self):
        for ref in ("a/b#1", "group/sub/project#3"):
            self.assertTrue(devflow.FILED_RE.match(ref), ref)
        for ref in ("project#3", "a//b#1", "a/b/#1", "a/b#x"):
            self.assertFalse(devflow.FILED_RE.match(ref), ref)

    def test_an_edit_never_drops_a_nested_reference(self):
        self.assertEqual(
            devflow.pr_records("Closes group/sub/project#3\nFiled: group/sub/project#4, a/b#1"),
            {"Closes group/sub/project#3", "Filed: group/sub/project#4", "Filed: a/b#1"},
        )


class QuickActions(unittest.TestCase):
    def test_lines_gitlab_would_run(self):
        for text, line in (
            ("/close", 1),
            ("a\n/title x\nb", 2),
            ("   /merge", 1),
            ("a\r\n/close\r\n", 2),
            ("a\r/x\n/close", 2),
            ("x\n/\rclose", 2),  # GitLab deletes a CR before it looks
            ("x\n\r/close", 2),
            ("```\n/close", 2),
            ("```\n/close\n```", 2),
            ("~~~\n/close\n~~~", 2),
            ("<!--\n/close\n-->", 2),
            # each of these ran on GitLab, though the line sits between two fence lines
            ("- a\n\n  ```\n/close\n  ```", 4),
            ("<!--\n```\n-->\n/close\n```\nx\n```", 4),
            ("<p>\n```\n</p>\n\n/close\n\n```\n```", 5),
        ):
            self.assertEqual(devflow.quick_action_line(text), line, repr(text))

    def test_an_edit_cannot_arm_a_hidden_command(self):
        body = "## Lessons\n\n- none\n\n<?\n\n## Notes\n\n- x:\n\n  ```\n/approve\n  ```\n\n?>\n"
        new = devflow.edited_body(body, "Lessons", "- one", "MR 7", pr=True)
        self.assertIsNotNone(devflow.quick_action_line(new))

    def test_lines_gitlab_keeps(self):
        for text in (
            "    /close",
            "/usr/bin/env python3",
            "- /close",
            "> /close",
            "run /close",
            "/",
            "/2",
        ):
            self.assertIsNone(devflow.quick_action_line(text), repr(text))


class ClosingRefs(unittest.TestCase):
    def test_what_gitlab_closes(self):  # each phrase probed with the MR's closes_issues
        url = "https://gitlab.example.com/a/b"
        for text, refs in (
            ("Implements #3", ["#3"]),
            ("Closing #3, #5 and #6", ["#3", "#5", "#6"]),
            ("Fixes issue #3", ["#3"]),
            ("Resolving issues #3, #5", ["#3", "#5"]),
            ("Implementing: #3", ["#3"]),
            ("Closes #3 #5", ["#3", "#5"]),
            ("Closes group/sub/project#3", ["group/sub/project#3"]),
            ("see #3", []),
            ("Closes\n#3", []),
            ("### Fixes\n\n#12 is old", []),
            ("Closes #3, https://gitlab.example.com/spec", ["#3"]),
            (f"Closes {url}/-/issues/3", [f"{url}/-/issues/3"]),
            (f"Closes {url}/-/work_items/3", [f"{url}/-/work_items/3"]),
            (f"Closes {url}/issues/3", [f"{url}/issues/3"]),
            (f"Closes {url}/-/issues/3#note_7, #5", [f"{url}/-/issues/3#note_7", "#5"]),
            (f"Closes {url}/-/issues/3?x=y and #5", [f"{url}/-/issues/3?x=y", "#5"]),
        ):
            self.assertEqual(devflow.gitlab_closing_refs(text), refs, text)

    def test_an_edit_that_drops_one_is_refused_on_gitlab(self):
        body = "## What\n\nImplements #12\n"
        with self.assertRaises(SystemExit), contextlib.redirect_stderr(io.StringIO()):
            devflow.edited_body(body, "What", "x", "MR 1", pr=True, closing=devflow.gitlab_closing_refs)
        self.assertEqual(devflow.edited_body(body, "What", "x", "PR 1", pr=True), "## What\n\nx\n")


class GitLabTitle(unittest.TestCase):
    def test_draft_forms_are_stripped(self):
        forge = devflow.GitLab(None)
        for title in ("Draft: x", "draft: x", "[Draft] x", "(DRAFT) x", "Draft: [draft] x", "Draft:x"):
            self.assertEqual(forge.ready_title(title), "x", title)
        self.assertEqual(forge.draft_title("Draft: x"), "Draft: x")
        self.assertEqual(forge.ready_title("Drafting: x"), "Drafting: x")
        self.assertEqual(forge.ready_title("WIP: x"), "WIP: x")


class GitLabShapes(unittest.TestCase):
    def test_the_sha_that_landed(self):
        base = {"iid": 1, "state": "merged", "source_project_id": 1, "target_project_id": 1, "sha": "s"}
        for extra, want in (
            ({}, "s"),
            ({"squash_commit_sha": "q"}, "q"),
            ({"squash_commit_sha": "q", "merge_commit_sha": "m"}, "m"),
            ({"state": "opened"}, None),
        ):
            self.assertEqual(devflow.gitlab_pull({**base, **extra})["merge_commit_sha"], want, extra)


if __name__ == "__main__":
    unittest.main()
