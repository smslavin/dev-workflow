## How work flows here

1. **Intent** is a GitHub issue: problem, outcome, constraints, open questions. Assignee = in progress; a merged PR with `Closes #N` = done.
2. **Plan** before code. Features use the `plan-change` skill, which writes `docs/plans/gh-<n>-<slug>.md`; bugs use `fix-bug` (failing test first, then tests locked).
3. **Build** against the plan. If the work departs from it, update the plan file in the same commit.
4. **Verify**: `scripts/verify.sh` must end with `VERIFY OK`. Paste the output before calling anything done, and record the result in the PR body with the commit it ran on; rerun and update it after later commits.
5. **Review** against `REVIEW.md` before merge.
6. **Parallel work**: one issue per git worktree (`claude --worktree gh-<n>`), and only when the plans touch different files. Assign each issue before starting.

The skills and hooks come from the `dev-workflow` plugin, which `.claude/settings.json` enables. Its hooks read `.claude/workflow.json`: <one sentence per rule: what is protected, what the test lock covers, which formatter runs on which files>.
