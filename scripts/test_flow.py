"""Unit tests for the pure text functions of flow. scripts/check-flow.sh runs them (python3 -I scripts/test_flow.py)."""

import importlib.machinery
import importlib.util
import pathlib
import unittest

path = pathlib.Path(__file__).resolve().parent.parent / "home/dot_local/bin/executable_flow"
loader = importlib.machinery.SourceFileLoader("flow", str(path))
spec = importlib.util.spec_from_loader("flow", loader)
flow = importlib.util.module_from_spec(spec)
loader.exec_module(flow)


class ReplaceSection(unittest.TestCase):
    def test_replaces_the_section_and_keeps_the_rest(self):
        body = "## A\n\none\n\n## Lessons\n\nold\n\n## C\n\nthree\n"
        self.assertEqual(
            flow.replace_section(body, "Lessons", "new\nlines"),
            "## A\n\none\n\n## Lessons\n\nnew\nlines\n\n## C\n\nthree\n",
        )

    def test_heading_at_the_end_of_the_file(self):
        head = "## A\n\none\n\n## Lessons"
        self.assertEqual(flow.replace_section(head + "\n", "Lessons", "x"), head + "\n\nx\n")
        self.assertEqual(flow.replace_section(head, "Lessons", "x"), head + "\n\nx")

    def test_a_heading_that_is_a_prefix_of_another_is_not_matched(self):
        body = "## Lessons learned\n\nkeep\n\n## Lesson\n\nold\n"
        out = flow.replace_section(body, "Lessons", "new")
        self.assertIn("## Lessons learned\n\nkeep\n", out)
        self.assertIn("## Lesson\n\nold\n", out)
        self.assertTrue(out.endswith("## Lessons\n\nnew\n"))

    def test_a_fenced_block_holding_a_heading_is_not_a_heading(self):
        body = "## A\n\n```md\n## Lessons\n\nfake\n```\n\n~~~\n## Lessons\n~~~\n\n## Lessons\n\nreal\n\n## Z\n\nz\n"
        out = flow.replace_section(body, "Lessons", "new")
        self.assertIn("```md\n## Lessons\n\nfake\n```", out)
        self.assertIn("~~~\n## Lessons\n~~~", out)
        self.assertTrue(out.endswith("## Lessons\n\nnew\n\n## Z\n\nz\n"))
        self.assertNotIn("real", out)

    def test_a_missing_section_goes_before_reference_or_at_the_end(self):
        self.assertEqual(
            flow.replace_section("## A\n\na\n\n## Reference\n\nr\n", "Lessons", "x"),
            "## A\n\na\n\n## Lessons\n\nx\n\n## Reference\n\nr\n",
        )
        self.assertEqual(flow.replace_section("## A\n\na\n", "Lessons", "x"), "## A\n\na\n\n## Lessons\n\nx\n")
        self.assertEqual(flow.replace_section("", "Lessons", "x"), "## Lessons\n\nx\n")

    def test_replacing_twice_changes_nothing_more(self):
        once = flow.replace_section("## A\n\na\n\n## Lessons\n\nold\n", "Lessons", "new")
        self.assertEqual(flow.replace_section(once, "Lessons", "new"), once)

    def test_a_level_one_heading_ends_a_section_but_a_level_three_does_not(self):
        body = "## A\n\nold\n\n### Sub\n\nsub\n\n# Top\n\ntop\n"
        out = flow.replace_section(body, "A", "new")
        self.assertEqual(out, "## A\n\nnew\n\n# Top\n\ntop\n")

    def test_the_trailing_newline_state_is_kept(self):
        for tail in ("", "\n", "\n\n\n"):
            body = "## A\n\na\n\n## Z\n\nz" + tail
            out = flow.replace_section(body, "A", "new")
            self.assertEqual(out, "## A\n\nnew\n\n## Z\n\nz" + tail)
            self.assertEqual(flow.replace_section(out, "A", "new"), out)

    def test_a_replaced_last_section_keeps_the_newline_state(self):
        self.assertEqual(flow.replace_section("## A\n\nold", "A", "n"), "## A\n\nn")
        self.assertEqual(flow.replace_section("## A\n\nold\n", "A", "n"), "## A\n\nn\n")

    def test_an_append_keeps_every_byte_before_it(self):
        for body in ("## A\n\na", "## A\n\na\n", "## A\n\na\n\n\n", "## A\r\n\r\na\r\n", "x\n\n"):
            out = flow.replace_section(body, "New", "t")
            self.assertTrue(out.startswith(body), repr(body))
            self.assertIn("## New\n\nt", out)
            self.assertEqual(out.endswith("\n"), body.endswith("\n"), repr(body))
            self.assertEqual(flow.replace_section(out, "New", "t"), out)

    def test_a_reference_insert_keeps_the_text_around_it(self):
        body = "## A\n\na\n\n\n## Reference\n\nr"
        out = flow.replace_section(body, "New", "t")
        self.assertTrue(out.startswith("## A\n\na\n\n\n## New\n\nt\n\n## Reference\n\nr"))
        self.assertTrue(out.endswith("## Reference\n\nr"))

    def test_other_sections_survive_byte_for_byte(self):
        before = "intro\r\n\r\n## Keep\r\n\r\ncrlf\r\n\r\n```md\r\n## Mid\r\n```\r\n\r\n"
        after = "## Lessons learned\n\n### Sub\n\nx\n\n\n## Z\n\nz\n\n"
        body = before + "## Mid\n\nold\n\n" + after
        out = flow.replace_section(body, "Mid", "new")
        self.assertTrue(out.startswith(before + "## Mid\n\nnew\n\n"))
        self.assertTrue(out.endswith(after))

    def test_unclosed_fence_and_heading_count(self):
        self.assertTrue(flow.unclosed_fence("a\n```\nb"))
        self.assertFalse(flow.unclosed_fence("a\n```\nb\n```\n"))
        self.assertFalse(flow.unclosed_fence("a\n```\nb\n```"))
        self.assertEqual(flow.heading_count("## A\n```\n## A\n```\n## A\n## AB\n", "A"), 2)

    def test_get_section(self):
        body = "## A\n\na\n\n## Lessons\n\n- x\n\n## C\n"
        self.assertEqual(flow.get_section(body, "Lessons"), "- x")
        self.assertIsNone(flow.get_section(body, "Lesson"))


class DocsClass(unittest.TestCase):
    def test_accepted_paths(self):
        for path in ("README.md", "docs/a.md", "docs/a/b.md", "CHANGELOG.MD"):
            self.assertTrue(flow.doc_path(path), path)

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
            self.assertFalse(flow.doc_path(path), path)

    def test_a_doc_about_rules_by_name_only_is_fine(self):
        self.assertTrue(flow.doc_path("docs/rules-of-thumb.md"))
        self.assertTrue(flow.doc_path("docs/skills-guide.md"))

    def test_a_rename_is_judged_by_both_names(self):
        self.assertFalse(flow.docs_only([{"filename": "docs/y.md", "previous_filename": "home/dot_claude/y.md"}]))
        self.assertTrue(flow.docs_only([{"filename": "docs/y.md", "previous_filename": "docs/x.md"}]))
        self.assertFalse(flow.docs_only([]))


class Renovate(unittest.TestCase):
    table = "| Package | Type | Update | Change |\n|---|---|---|---|\n| [a](u) | action | minor | x |\n"

    def test_reads_the_update_column(self):
        self.assertEqual(flow.renovate_updates("intro\n\n" + self.table + "\n---\n"), ["minor"])

    def test_a_table_after_the_first_rule_does_not_count(self):
        self.assertEqual(flow.renovate_updates("intro\n\n---\n\n" + self.table), [])

    def test_the_update_column_may_move(self):
        self.assertEqual(flow.renovate_updates(self.table.replace("Type | Update", "Update | Type")), ["action"])


class RealRenovateBodies(unittest.TestCase):
    def body(self, name):
        import json

        return json.loads((path.parent.parent.parent.parent / "scripts/fixtures/flow" / name).read_text())["body"]

    def test_the_captured_tables(self):
        self.assertEqual(flow.renovate_updates(self.body("pull-renovate-27.json")), ["minor"])
        self.assertEqual(flow.renovate_updates(self.body("pull-renovate-26.json")), ["patch"])

    def test_the_update_column_is_found_by_name(self):
        # stand-in: a header without Type
        table = "| Package | Update | Change |\n|---|---|---|\n| [a](u) | patch | x |\n| [b](u) | major | y |\n"
        self.assertEqual(flow.renovate_updates("intro\n\n" + table), ["patch", "major"])

    def test_the_header_must_start_with_package(self):
        self.assertEqual(flow.renovate_updates("| Type | Package | Update |\n|---|---|---|\n| a | b | patch |\n"), [])


class Lessons(unittest.TestCase):
    def test_items_join_continuation_lines_and_skip_comments_and_filed(self):
        sec = "<!-- c -->\n- First,\n  continued.\n- Second\nFiled: a/b#1"
        self.assertEqual(flow.lesson_items(sec), [{"n": 1, "text": "First, continued."}, {"n": 2, "text": "Second"}])

    def test_none_is_an_empty_list(self):
        self.assertEqual(flow.lesson_items("none"), [])

    def test_prose_without_items_fails_loud(self):
        with self.assertRaises(SystemExit):
            flow.lesson_items("some prose")

    def test_add_filed_appends_or_extends(self):
        self.assertEqual(flow.add_filed("- x", ["a/b#1"]), "- x\n\nFiled: a/b#1")
        self.assertEqual(flow.add_filed("- x\n\nFiled: a/b#1", ["a/b#1", "c/d#2"]), "- x\n\nFiled: a/b#1, c/d#2")


if __name__ == "__main__":
    unittest.main()
