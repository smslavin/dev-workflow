# Shared by the hooks: JSON lookups without jq, and path handling that works in
# Git Bash on Windows as well as on macOS and Linux. Needs bash 3.2+ and awk.

lib_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# json_flat < file.json  → <path>\t<value> lines (see json.awk)
json_flat() { awk -f "$lib_dir/json.awk"; }

# json_get <path>  (stdin: json_flat output) → first value at <path>
json_get() { awk -F'\t' -v k="$1" '$1 == k { print substr($0, length(k) + 2); exit }'; }

# json_list <name>  (stdin: json_flat output) → the values of the string array <name>
json_list() {
  awk -F'\t' -v k="$1" 'index($1, k ".") == 1 && substr($1, length(k) + 2) ~ /^[0-9]+$/ {
    print substr($0, length($1) + 2) }'
}

# json_pairs <name> <a> <b>  → "<a>\t<b>" for each object in the array <name>
json_pairs() {
  awk -F'\t' -v k="$1" -v a="$2" -v b="$3" '
    index($1, k ".") == 1 {
      rest = substr($1, length(k) + 2); n = index(rest, ".")
      if (n == 0) next
      i = substr(rest, 1, n - 1); f = substr(rest, n + 1)
      if (i !~ /^[0-9]+$/) next
      v = substr($0, length($1) + 2)
      if (f == a) { A[i] = v; if (i + 0 > max) max = i + 0; seen = 1 }
      if (f == b) B[i] = v
    }
    END { if (seen) for (i = 0; i <= max; i++) if (i in A) print A[i] "\t" B[i] }'
}

on_windows() {
  [ -n "${DEV_WORKFLOW_ASSUME_WINDOWS:-}" ] && return 0  # tests only
  case "$(uname -s 2>/dev/null)" in MINGW* | MSYS* | CYGWIN*) return 0 ;; esac
  return 1
}

# norm_path <path> → forward slashes; on Windows C:\x, c:/x and /c/x all become c:/x
norm_path() {
  local p="$1" drive
  if on_windows; then
    p="$(printf '%s' "$p" | tr '\\' '/')"
    if [[ "$p" =~ ^/([a-zA-Z])/(.*)$ ]]; then
      p="${BASH_REMATCH[1]}:/${BASH_REMATCH[2]}"
    fi
    if [[ "$p" =~ ^([a-zA-Z]):(.*)$ ]]; then
      drive="$(printf '%s' "${BASH_REMATCH[1]}" | tr 'A-Z' 'a-z')"
      p="$drive:${BASH_REMATCH[2]}"
    fi
  fi
  while [ "${#p}" -gt 1 ] && [ "${p%/}" != "$p" ]; do p="${p%/}"; done
  printf '%s' "$p"
}

# rel_path <root> <file> → <file> relative to <root>, or nothing if outside it.
# Both already normalized. Case-insensitive on Windows, like its file system.
rel_path() {
  local root="$1" file="$2" r f
  if on_windows; then
    r="$(printf '%s' "$root" | tr 'A-Z' 'a-z')"; f="$(printf '%s' "$file" | tr 'A-Z' 'a-z')"
  else
    r="$root"; f="$file"
  fi
  case "$f" in "$r"/*) printf '%s' "${file:${#root}+1}" ;; esac
}

# session_dir <hook input, flattened> → normalized folder the session runs in. Only
# relative tool paths are resolved against it; the rules come from config_roots.
session_dir() {
  local dir="${CLAUDE_PROJECT_DIR:-}"
  [ -n "$dir" ] || dir="$(printf '%s\n' "$1" | json_get cwd)"
  [ -n "$dir" ] || dir="$(pwd)"
  norm_path "$dir"
}

# config_roots <file> → each folder above <file> holding .claude/workflow.json, nearest
# first. <file> is absolute and normalized; it need not exist yet. Walking up from the
# file, not the session folder, applies each repo's rules when a session is opened in a
# parent folder or a multi-root workspace.
config_roots() {
  local dir="${1%/*}" parent
  while [ -n "$dir" ]; do
    if [ -f "$dir/.claude/workflow.json" ]; then printf '%s\n' "$dir"; fi
    parent="${dir%/*}"
    [ "$parent" != "$dir" ] || break  # c: on Windows has no parent
    dir="$parent"
  done
  return 0
}

# edit_targets <hook input, flattened> → the files the tool call writes, one per line;
# nothing for a tool that writes no file. Claude Code sends Edit/Write/MultiEdit/
# NotebookEdit with tool_input.file_path or notebook_path, and only for the tools the
# matcher names. GitHub Copilot reads the same plugin but its tools have other names
# and camelCase fields (filePath; replacements[].filePath; apply_patch puts the paths
# inside its patch text), and VS Code ignores the matcher and runs the hook for every
# tool, reads included. So the tool name is checked here, not only in hooks.json.
edit_targets() {
  local input="$1" tool args
  tool="$(printf '%s\n' "$input" | json_get tool_name)"
  [ -n "$tool" ] || tool="$(printf '%s\n' "$input" | json_get toolName)"
  case "$tool" in
    "" | Edit | Write | MultiEdit | NotebookEdit) ;;  # Claude Code ("" for older callers)
    create_file | replace_string_in_file | multi_replace_string_in_file | \
      insert_edit_into_file | edit_notebook_file | apply_patch) ;;  # VS Code, model names
    copilot_createFile | copilot_replaceString | copilot_multiReplaceString | \
      copilot_insertEdit | copilot_editNotebook | copilot_applyPatch | \
      createFile | replaceString | multiReplaceString | insertEdit | editNotebook | applyPatch) ;;
    create | edit | str_replace | insert | str_replace_editor) ;;  # Copilot CLI
    *) return 0 ;;
  esac
  # Tool arguments as one JSON string (the camelCase toolArgs form): flatten them too.
  args="$(printf '%s\n' "$input" | awk -F'\t' '($1 == "tool_input" || $1 == "toolArgs") && $2 ~ /^[ ]*\{/ {
    print substr($0, length($1) + 2); exit }')"
  [ -z "$args" ] || input="$input"$'\n'"$(printf '%s' "$args" | json_flat | sed 's/^/tool_input./')"
  [ "$(printf '%s\n' "$input" | json_get tool_input.command)" = view ] && return 0
  printf '%s\n' "$input" | awk -F'\t' '
    { k = $1; sub(/^(tool_input|toolArgs)\./, "", k); if (k == $1) next
      v = substr($0, length($1) + 2) }
    k ~ /^(file_path|notebook_path|filePath|path)$/ { print v; next }
    k ~ /^(replacements|edits)\.[0-9]+\.(file_path|filePath|path)$/ { print v; next }
    k ~ /^(input|patch)$/ {  # apply_patch text; newlines arrive as a literal \n
      n = split(v, lines, /\\n/)
      for (i = 1; i <= n; i++)
        if (match(lines[i], /^\*\*\* (Add|Update|Delete) File: |^\*\*\* Move to: /))
          print substr(lines[i], RLENGTH + 1)
    }' | tr -d '\r' | awk '!seen[$0]++'
}

# abs_path <root> <path> → <path>, joined to <root> when relative; both normalized
abs_path() {
  case "$2" in
    /* | [a-zA-Z]:/*) printf '%s' "$2" ;;
    *) printf '%s/%s' "$1" "${2#./}" ;;
  esac
}
