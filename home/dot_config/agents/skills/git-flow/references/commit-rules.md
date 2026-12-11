# Commit rules: hooks, timeouts, folding a fix

Moved from §2 of SKILL.md.

- The pre-commit and pre-push hooks usually run them (makefile skill, "Wiring").
- Fix any failure. **Never use `--no-verify`.**
- If the hooks need mise's `[env]` (sops-decrypted credentials, say for `terraform init`) and the shell isn't
    mise-activated (an agent's bash), run them under it: `mise exec -- git commit …` and, now that the gate runs on
    push, `mise exec -- git push …`.
- The hooks can take minutes (a gate with database tests, `make lint` in a fresh worktree). Give `git commit`,
    `git push`, `make lint` and `make audit` the long Bash timeout (600000 ms), so a slow hook isn't read as a hang
    and the call doesn't move to the background.
- Confirm each commit with `git log -1 --oneline`: rtk shortens the commit output to `ok`, which doesn't say whether
  the commit landed or which one it amended.
- After a commit the hook refused, no commit exists: check `git log -1` before any `--amend`, or it rewrites the
  previous commit. Never combine `-m` with `--amend --no-edit` (`-m` wins).
- Each commit must stand on its own: with fast-forward merges, `main` gets the branch's commits as they are.
- **Fold a fix into an earlier local commit** (one that broke a test, say) only while the branch is unpushed. In a
  worktree `git rebase -i --autosquash` is refused (the guard rejects `GIT_SEQUENCE_EDITOR`), so, one call each:
  `git branch <backup>`, `git reset --hard <commit>`, the fix, `git commit --amend --no-edit`, then
  `git cherry-pick <commit>..<backup>` for the later commits. `git diff <backup> HEAD` must show only the fix before
  `git branch -D <backup>`. Pushed commits get a follow-up commit instead (§3).
