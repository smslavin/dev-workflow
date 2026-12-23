#!/usr/bin/env bash
# PostToolUse: format each edited file with the command .claude/workflow.json
# (nearest one above the file) maps to its extension, e.g. "format": {"py": ".venv/bin/black -q"}.
# Paths matching a "format_skip" glob (submodules, vendored code) are left alone.
# The command runs from the repo root with the file path appended. A command
# under .venv/bin/ also finds .venv/Scripts/ (a Windows venv). A missing
# formatter is skipped; formatting never blocks an edit (verify.sh checks it).
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

input="$(json_flat)"
targets="$(edit_targets "$input")"
[ -n "$targets" ] || exit 0

session="$(session_dir "$input")"
on_windows && shopt -s nocasematch  # Windows paths are case-insensitive

# The nearest workflow.json above each file picks its formatter.
while IFS= read -r file; do
  [ -n "$file" ] || continue
  file="$(abs_path "$session" "$(norm_path "$file")")"
  [ -f "$file" ] || continue
  root="$(config_roots "$file" | sed -n 1p)"
  [ -n "$root" ] || continue
  rel="$(rel_path "$root" "$file")"
  [ -n "$rel" ] || continue
  rules="$(json_flat < "$root/.claude/workflow.json")"
  skips="$(printf '%s\n' "$rules" | json_list format_skip)"
  cmd="$(printf '%s\n' "$rules" | json_get "format.${file##*.}")"
  [ -n "$cmd" ] || continue
  skip=
  while IFS= read -r pattern; do
    [ -n "$pattern" ] || continue
    # shellcheck disable=SC2254  # unquoted on purpose: the pattern is a glob
    case "$rel" in $pattern) skip=1 ;; esac
  done <<<"$skips"
  [ -z "$skip" ] || continue
  cd "$root" || continue
  read -ra argv <<<"$cmd"
  if ! command -v "${argv[0]}" >/dev/null 2>&1; then
    case "${argv[0]}" in
      */bin/*) alt="${argv[0]%%/bin/*}/Scripts/${argv[0]#*/bin/}" ;;
      *) continue ;;
    esac
    if command -v "$alt" >/dev/null 2>&1; then argv[0]="$alt"
    elif [ -x "$alt.exe" ]; then argv[0]="$alt.exe"
    else continue
    fi
  fi
  "${argv[@]}" "$file" >/dev/null 2>&1
done <<<"$targets"
exit 0
