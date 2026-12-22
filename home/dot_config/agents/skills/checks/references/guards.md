# Guards: allow the prescribed form, check the state after the call

A guard over the agent's commands works in two layers, and neither parses shell text to guess what a command will
do. Text guards leak: the push guard (#371) had 21 tested bypasses after four review rounds, and the Bash
main-worktree guard gave 74 prompts and 0 catches (#378). Both were deleted.

**Permission rules allow exactly the prescribed form and ask on the rest** (`rules/claude-config.md`, the flag and
guard bullets). An exemption inside a guard (a case it lets through) is a guard too, built as an allowlist from the
start, not as a path or shape rule. In #325 the exemption "a missing dir under `.claude/worktrees/<name>/` is a
worktree being created" fell to a failed `cd` after `;`, `git commit` in a plain directory there, and a symlink the
command makes.

**A check of what the call changed runs after it**, against a baseline the same call took:

- Pre snapshots the state, keyed by the call's id; Post compares the state with that snapshot. With no baseline the
  check says nothing (the case doesn't apply) or "check failed", never a guess: it doesn't compare against an
  assumed state such as "clean on main".
- Its advice asks the agent whether its own command made the change, and to undo only that. It never tells the agent
  to restore or clean a file it can't attribute: that may be the user's work, or another session's.

Example: `home/dot_claude/hooks/executable_main-worktree-state.sh` (#378). Its first version, with no snapshot,
compared the main checkout against "clean on main" and told the agent to `git restore`/`git clean` every dirty file;
`/code-review` caught it, and ff411fa fixed it.

**Test a hook with a command fed through a file.** A test command holds the text the session's own ask rules and
hooks watch for, so they prompt on the test itself (twice in #371). Write the command to a file with the Write tool,
then build the hook input from it and pipe that into the hook: the text never reaches a Bash call. The input carries
every field the hook reads, or the hook exits as "not applicable" and the test passes on silence:

```bash
jq -n --rawfile c <file> --arg ev PreToolUse --arg id t1 --arg cwd "$PWD" \
  '{hook_event_name: $ev, tool_use_id: $id, tool_name: "Bash", cwd: $cwd, tool_input: {command: $c}}'
```

A case that should report fails when the hook prints nothing. Example: `scripts/check-main-worktree-state.sh`.

**After fixing review findings in a guard or hook, review the fix commit's own range** before pushing, not only the
whole branch: `/code-review high` on `<before>...<after>`, pinned to the two hashes. In #293 the branch review's fixes
(8a9e1a6) had 3 regressions that only the range review caught.
