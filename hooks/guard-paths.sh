#!/usr/bin/env bash
# PreToolUse guard for file edits, driven by .claude/workflow.json in the edited
# file's repo, and in any repo above it:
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

session="$(session_dir "$input")"

block() {
  local msg="BLOCKED: $rel: $1" esc
  esc="${msg//\\/\\\\}"; esc="${esc//\"/\\\"}"
  printf '{"permissionDecision":"deny","permissionDecisionReason":"%s"}\n' "$esc"
  echo "$msg" >&2
  exit 2
}
on_windows && shopt -s nocasematch  # Windows paths are case-insensitive

# check <root> <file>: the rules of <root>/.claude/workflow.json, globs relative to <root>
check() {
  local root="$1" rules pattern reason lock
  rel="$(rel_path "$root" "$2")"
  [ -n "$rel" ] || return 0
  rules="$(json_flat < "$root/.claude/workflow.json")"

  while IFS="$(printf '\t')" read -r pattern reason; do
    [ -n "$pattern" ] || continue
    # shellcheck disable=SC2254  # unquoted on purpose: the pattern is a glob
    case "$rel" in $pattern) block "$reason" ;; esac
  done <<<"$(printf '%s\n' "$rules" | json_pairs protected path reason)"

  # Test lock: the fix-bug skill sets it after committing the failing test, so the
  # fix cannot weaken the test that proves it.
  lock="$root/.claude/state/tests-locked"
  [ -f "$lock" ] || return 0
  while IFS= read -r pattern; do
    [ -n "$pattern" ] || continue
    # shellcheck disable=SC2254
    case "$rel" in $pattern)
      block "tests are locked for a bug fix ($(head -n 1 "$lock" | tr -d '\r')). Fix the code, not the test. If the test itself is wrong, stop and tell the user; they can run 'rm .claude/state/tests-locked'." ;;
    esac
  done <<<"$(printf '%s\n' "$rules" | json_list tests)"
}

# Every workflow.json above the file applies, not just the nearest, so a parent repo
# that protects a submodule keeps doing so after the submodule gets its own rules.
while IFS= read -r file; do
  [ -n "$file" ] || continue
  file="$(abs_path "$session" "$(norm_path "$file")")"
  while IFS= read -r root; do
    [ -n "$root" ] || continue
    check "$root" "$file"
  done <<<"$(config_roots "$file")"
done <<<"$targets"

exit 0
