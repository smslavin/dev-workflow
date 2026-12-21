#!/usr/bin/env bash
# PreToolUse guard for Edit/Write/MultiEdit/NotebookEdit, driven by
# .claude/workflow.json:
#   "protected": [{"path": "<glob>", "reason": "..."}]  never edited
#   "tests":     ["<glob>", ...]  frozen while .claude/state/tests-locked exists
# Globs match the path relative to the repo root, with forward slashes; * also
# matches /. On Windows, matching ignores case, as the file system does. Exit 2 blocks the edit; stderr is shown to Claude as the reason.
# Needs bash and awk only (Git Bash on Windows), no jq.
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

input="$(json_flat)"
file="$(printf '%s\n' "$input" | json_get tool_input.file_path)"
[ -n "$file" ] || file="$(printf '%s\n' "$input" | json_get tool_input.notebook_path)"
[ -n "$file" ] || exit 0

root="$(project_root "$input")"
config="$root/.claude/workflow.json"
[ -f "$config" ] || exit 0
rules="$(json_flat < "$config")"

rel="$(rel_path "$root" "$(norm_path "$file")")"
[ -n "$rel" ] || exit 0  # outside the project: not this repo's rules

block() { echo "BLOCKED: $rel: $1" >&2; exit 2; }
on_windows && shopt -s nocasematch  # Windows paths are case-insensitive

while IFS="$(printf '\t')" read -r pattern reason; do
  [ -n "$pattern" ] || continue
  # shellcheck disable=SC2254  # unquoted on purpose: the pattern is a glob
  case "$rel" in $pattern) block "$reason" ;; esac
done < <(printf '%s\n' "$rules" | json_pairs protected path reason)

# Test lock: the fix-bug skill sets it after committing the failing test, so the
# fix cannot weaken the test that proves it.
lock="$root/.claude/state/tests-locked"
if [ -f "$lock" ]; then
  while IFS= read -r pattern; do
    [ -n "$pattern" ] || continue
    # shellcheck disable=SC2254
    case "$rel" in $pattern)
      block "tests are locked for a bug fix ($(head -n 1 "$lock" | tr -d '\r')). Fix the code, not the test. If the test itself is wrong, stop and tell the user; they can run 'rm .claude/state/tests-locked'." ;;
    esac
  done < <(printf '%s\n' "$rules" | json_list tests)
fi

exit 0
