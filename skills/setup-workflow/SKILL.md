---
name: setup-workflow
description: Fit the issue → plan → verify → review loop to a repository - write its scripts/verify.sh from CI, .claude/workflow.json, REVIEW.md, docs/plans/ and the CLAUDE.md workflow section, then run it. Use when the user says "set up the workflow", "add dev-workflow to this repo", "/setup-workflow", or starts a new project that should follow the loop.
---

# Set up the workflow in a repo

The plugin brings the skills and hooks. What differs per repo is committed to the repo:
a verify script that runs what CI runs, the hook rules, the review passes, and the
CLAUDE.md section. This skill writes those, runs them, and reports what it found.
Templates are in `templates/` next to this file.

Change nothing until step 3. Commit nothing unless the user asks.

## 1. Survey

Read before writing anything:

- `git status` (must be clean), current branch, `git remote get-url origin`
- CI: every file in `.github/workflows/`. Note each job's exact commands and flags, the
  language versions, and the steps that need infrastructure (Docker, secrets, a broker)
- Manifests and tools: `pyproject.toml`, `requirements*.txt`, `Cargo.toml`,
  `package.json`; the formatter and linters CI runs, at the versions CI installs
- Tests: where they live (`tests/`, `*_test.go`, `*.test.ts`, or inline in the source as
  Rust `#[cfg(test)]` modules), and how CI selects them (markers, filters)
- Docs: CLAUDE.md, AGENTS.md, README.md. A CLAUDE.md in a parent folder outside the repo
  doesn't travel with the repo: flag it if it is stale, don't edit it
- Tracker: `gh issue list`, and whether `.beads/`, `bd` hooks (`git config core.hooksPath`)
  or a different tracker named in CLAUDE.md are in use
- Generated, vendored and submodule paths (`git submodule status`, `.gitignore`)

## 2. Ask only what you cannot derive

Show the survey in a few lines, then ask about real decisions only:

- **Tracker**: GitHub issues is the default. If the repo uses beads or another tracker,
  ask whether to switch. Don't switch without a yes.
- **No CI**: say so, and propose what `verify.sh` should check (the formatter, the tests,
  the docs' own claims such as an example's expected output). Offer a CI workflow that
  runs `verify.sh` as a follow-up, not part of this change.

## 3. Write the files

On a branch: `git switch -c chore/dev-workflow`.

**`scripts/verify.sh`** (executable). Runs what CI runs, same commands and flags, against
a local environment, and ends with `echo "VERIFY OK"` under `set -euo pipefail`. Rules:
- `--setup` builds the environment CI uses (`uv venv` + the same extras, `npm ci`, …)
  when the checks need one; without it, the script says how to create it
- a CI step that needs infrastructure stays CI-only: a comment names it, and CLAUDE.md
  says when to run it by hand
- prefer commands over pipelines whose exit status can hide a failure
- it must also run in Git Bash on Windows: find the venv's binaries with
  `bin=.venv/bin; [ -d .venv/Scripts ] && bin=.venv/Scripts` and call `"$bin/black"`,
  and use `python` from that venv rather than `python3` from the system
- if a check needs isolation (an example that writes state next to itself), run it in a
  fresh temporary copy of the tracked files

**`.claude/workflow.json`** from `templates/workflow.json`:
- `protected`: build output, submodules, generated files, frozen releases, each with a
  reason that says what to edit instead
- `tests`: globs for test files, frozen while `fix-bug`'s lock is on. Leave it empty when
  tests sit in the source files (inline Rust tests); `fix-bug` then checks by diff. Where
  a doc's stated output is the test, the doc is the test path
- `format`: extension → formatter command, run from the repo root with the file appended
  (`".venv/bin/black -q"`, `"rustfmt --edition 2021"`). A `.venv/bin/` command also
  finds `.venv/Scripts/` on Windows, so write the macOS/Linux form. `format_skip`:
  submodule or vendored globs

**`.claude/settings.json`**: merge `templates/settings.json` into any existing file.
Never drop existing keys. If the repo's settings already define hooks that run
`guard-paths.sh` or `format.sh` (an older copy of this workflow), remove those entries
and the copied scripts, or the hooks run twice. Repo-specific hooks stay.

**`docs/plans/README.md`** and **`docs/plans/_template.md`** from `templates/plans-README.md`
and `templates/plans-template.md`, unchanged.

**`REVIEW.md`** from `templates/REVIEW.md`. Fill every `<…>` from the survey: the domain
pass names this repo's real invariants (a contract others consume, a safety path, data
with no other source). If you can't name one, ask; don't write a generic one.

**CLAUDE.md**: add `templates/claude-section.md` near the top, filled in for this repo's
hook rules. Point the testing section at `scripts/verify.sh` with the healthy result
(count and time). If the repo has no CLAUDE.md, write a short one: what the repo is and
owns, the rules and settled decisions you found, testing. Rules only, no tour of the code.
If the repo has AGENTS.md, point it at CLAUDE.md's workflow.

**`.gitignore`**: add `.claude/state/` (the test lock).

**`.gitattributes`**: add `*.sh text eol=lf`. Git for Windows checks text out with CRLF
by default, and bash fails on a CRLF script with `$'\r': command not found`.

## 4. Run it

- Run `scripts/verify.sh` (after `--setup` if needed). Paste the output.
- If it fails, find out whether main fails the same way in CI (`gh run list --branch main`).
  A break that is not this change's fault, such as a new advisory or an upstream image
  change, gets its own PR, separate from this one.
- If the checks surface drift (unformatted files nothing enforced, docs that no longer
  match behavior), fix small mechanical cases in a separate commit and list them. Anything
  bigger becomes an issue.
- Probe the hooks: pipe `{"tool_input":{"file_path":"<repo>/<protected path>"}}` into
  `${CLAUDE_PLUGIN_ROOT}/hooks/guard-paths.sh` and expect exit 2 (the hook finds the repo
  from the file path); probe `format.sh` on a throwaway file and delete it.

## 5. Hand off

Report the files written, the verify output, the drift found, and the follow-ups (no CI,
a stale parent CLAUDE.md, a tracker left as is). Then ask whether to commit, push and
open a draft PR.
