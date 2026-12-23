#!/usr/bin/env bash
# PreToolUse guard for file edits, driven by .claude/workflow.json:
#   "protected": [{"path": "<glob>", "reason": "..."}]  never edited
#   "tests":     ["<glob>", ...]  frozen while .claude/state/tests-locked exists
# Globs match the path relative to the repo root, with forward slashes; * also
# matches /. On Windows, matching ignores case, as the file system does.
# Exit 2 blocks the edit. The reason goes to stderr (Claude Code, VS Code Copilot)
# and as JSON to stdout (Copilot CLI). Which tools write files: see edit_targets.
# Needs bash and awk only (Git Bash on Windows), no jq.
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

input="$(json_flat)"
targets="$(edit_targets "$input")"
[ -n "$targets" ] || exit 0

root="$(project_root "$input")"
config="$root/.claude/workflow.json"
[ -f "$config" ] || exit 0
rules="$(json_flat < "$config")"
protected="$(printf '%s\n' "$rules" | json_pairs protected path reason)"
tests="$(printf '%s\n' "$rules" | json_list tests)"
lock="$root/.claude/state/tests-locked"

block() {
  local msg="BLOCKED: $rel: $1" esc
  esc="${msg//\\/\\\\}"; esc="${esc//\"/\\\"}"
  printf '{"permissionDecision":"deny","permissionDecisionReason":"%s"}\n' "$esc"
  echo "$msg" >&2
  exit 2
}
on_windows && shopt -s nocasematch  # Windows paths are case-insensitive

while IFS= read -r file; do
  [ -n "$file" ] || continue
  rel="$(rel_path "$root" "$(abs_path "$root" "$(norm_path "$file")")")"
  [ -n "$rel" ] || continue  # outside the project: not this repo's rules

  while IFS="$(printf '\t')" read -r pattern reason; do
    [ -n "$pattern" ] || continue
    # shellcheck disable=SC2254  # unquoted on purpose: the pattern is a glob
    case "$rel" in $pattern) block "$reason" ;; esac
  done <<<"$protected"

  # Test lock: the fix-bug skill sets it after committing the failing test, so the
  # fix cannot weaken the test that proves it.
  [ -f "$lock" ] || continue
  while IFS= read -r pattern; do
    [ -n "$pattern" ] || continue
    # shellcheck disable=SC2254
    case "$rel" in $pattern)
      block "tests are locked for a bug fix ($(head -n 1 "$lock" | tr -d '\r')). Fix the code, not the test. If the test itself is wrong, stop and tell the user; they can run 'rm .claude/state/tests-locked'." ;;
    esac
  done <<<"$tests"
done <<<"$targets"

exit 0
