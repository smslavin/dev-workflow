#!/usr/bin/env bash
# PostToolUse: format the edited file with the command .claude/workflow.json
# maps to its extension, e.g. "format": {"py": ".venv/bin/black -q"}.
# Paths matching a "format_skip" glob (submodules, vendored code) are left alone.
# The command runs from the repo root with the file path appended. A command
# under .venv/bin/ also finds .venv/Scripts/ (a Windows venv). A missing
# formatter is skipped; formatting never blocks an edit (verify.sh checks it).
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

input="$(json_flat)"
file="$(printf '%s\n' "$input" | json_get tool_input.file_path)"
[ -n "$file" ] || exit 0
file="$(norm_path "$file")"
[ -f "$file" ] || exit 0

root="$(project_root "$input")"
config="$root/.claude/workflow.json"
[ -f "$config" ] || exit 0
rules="$(json_flat < "$config")"

rel="$(rel_path "$root" "$file")"
[ -n "$rel" ] || exit 0
on_windows && shopt -s nocasematch  # Windows paths are case-insensitive

cmd="$(printf '%s\n' "$rules" | json_get "format.${file##*.}")"
[ -n "$cmd" ] || exit 0

while IFS= read -r pattern; do
  [ -n "$pattern" ] || continue
  # shellcheck disable=SC2254  # unquoted on purpose: the pattern is a glob
  case "$rel" in $pattern) exit 0 ;; esac
done < <(printf '%s\n' "$rules" | json_list format_skip)

cd "$root" || exit 0
read -ra argv <<<"$cmd"
if ! command -v "${argv[0]}" >/dev/null 2>&1; then
  case "${argv[0]}" in
    */bin/*) alt="${argv[0]%%/bin/*}/Scripts/${argv[0]#*/bin/}" ;;
    *) exit 0 ;;
  esac
  if command -v "$alt" >/dev/null 2>&1; then argv[0]="$alt"
  elif [ -x "$alt.exe" ]; then argv[0]="$alt.exe"
  else exit 0
  fi
fi
"${argv[@]}" "$file" >/dev/null 2>&1
exit 0
