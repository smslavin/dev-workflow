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

# project_root <hook input, flattened> → normalized project directory
project_root() {
  local dir="${CLAUDE_PROJECT_DIR:-}"
  [ -n "$dir" ] || dir="$(printf '%s\n' "$1" | json_get cwd)"
  [ -n "$dir" ] || dir="$(pwd)"
  norm_path "$dir"
}
