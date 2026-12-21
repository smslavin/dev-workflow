#!/usr/bin/env bash
# Feeds hook input JSON to both hooks against a throwaway repo and checks the
# exit codes and the formatter's effect, then unit-tests the path helpers in
# Windows mode. Prints one line per case; exits 1 if any case fails.
# BASH_UNDER_TEST picks the bash that runs the hooks (default: bash on PATH).
set -uo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
sh="${BASH_UNDER_TEST:-bash}"
tmp="$(mktemp -d)"
trap 'rm -r "$tmp"' EXIT
repo="$tmp/repo with space"
mkdir -p "$repo/.claude" "$repo/build" "$repo/vendor" "$repo/.venv/Scripts"
fails=0

check() {  # check <name> <got> <want>
  if [ "$2" = "$3" ]; then echo "ok    $1 -> $2"; else echo "FAIL  $1 -> $2, want $3"; fails=$((fails + 1)); fi
}

# guard <name> <expected exit> <file_path as sent> [env...]
guard() {
  local name="$1" want="$2" path="$3"; shift 3
  path="${path//\\/\\\\}"  # JSON-escape backslashes
  printf '{"tool_input":{"file_path":"%s"}}' "$path" |
    env CLAUDE_PROJECT_DIR="$repo" "$@" "$sh" "$here/hooks/guard-paths.sh" >/dev/null 2>&1
  check "guard $name" "$?" "$want"
}

# raw <name> <expected exit> <hook input JSON> [env...]
raw() {
  local name="$1" want="$2" json="$3"; shift 3
  printf '%s' "$json" | env CLAUDE_PROJECT_DIR="$repo" "$@" "$sh" "$here/hooks/guard-paths.sh" >/dev/null 2>&1
  check "guard $name" "$?" "$want"
}

guard "no workflow.json: allow" 0 "$repo/build/x"

cat > "$repo/.claude/workflow.json" <<'JSON'
{
  "protected": [
    { "path": "build/*", "reason": "generated \"build\" output" },
    { "reason": "keys in any order", "path": "dist/*" }
  ],
  "tests": ["tests/*", "*/README.md"],
  "format": { "txt": "tr-upper", "dat": ".venv/bin/tr-upper" },
  "format_skip": ["vendor/*"]
}
JSON

guard "protected" 2 "$repo/build/x.pdf"
guard "protected, nested" 2 "$repo/build/sub/dir/x"
guard "protected, second rule" 2 "$repo/dist/app.js"
guard "ordinary file" 0 "$repo/src/a.py"
guard "tests unlocked" 0 "$repo/tests/test_a.py"
guard "file outside the repo" 0 "/elsewhere/build/x"
guard "sibling dir sharing a prefix" 0 "$repo-other/build/x"
raw "notebook_path" 2 "{\"tool_input\":{\"notebook_path\":\"$repo/build/n.ipynb\"}}"
raw "cwd when CLAUDE_PROJECT_DIR is unset" 2 "{\"cwd\":\"$repo\",\"tool_input\":{\"file_path\":\"$repo/build/x\"}}" CLAUDE_PROJECT_DIR=
raw "escapes, newlines and nesting in other fields" 2 \
  "{\"tool_input\":{\"old_string\":\"a\\nb \\\"q\\\" [1,{}] \\\\\",\"edits\":[{\"x\":1}],\"file_path\":\"$repo/build/x\"}}"

mkdir -p "$repo/.claude/state"; printf '#5 abc123\r\n' > "$repo/.claude/state/tests-locked"
guard "tests locked" 2 "$repo/tests/test_a.py"
guard "doc-as-test locked" 2 "$repo/03_example/README.md"
guard "top-level README not matched" 0 "$repo/README.md"
guard "code editable while locked" 0 "$repo/src/a.py"
rm -r "$repo/.claude/state"

# CRLF workflow.json, as an editor on Windows may save it
cp "$repo/.claude/workflow.json" "$tmp/lf.json"
sed 's/$/\r/' "$tmp/lf.json" > "$repo/.claude/workflow.json"
guard "CRLF workflow.json" 2 "$repo/build/x.pdf"
cp "$tmp/lf.json" "$repo/.claude/workflow.json"

# Windows mode, end to end: the same repo addressed with backslashes.
W="DEV_WORKFLOW_ASSUME_WINDOWS=1"
guard "windows: backslash path" 2 "$(printf '%s' "$repo/build/x.pdf" | tr '/' '\\')" "$W"
guard "windows: mixed slashes" 2 "$repo\\build\\x.pdf" "$W"
guard "windows: path in another case" 2 "$(printf '%s' "$repo/build/x.pdf" | tr 'a-z' 'A-Z')" "$W"
guard "not windows: case matters" 0 "$repo/BUILD/x.pdf"
guard "windows: ordinary file" 0 "$repo\\src\\a.py" "$W"

# Windows mode, path helpers: drive letters can't exist on this machine.
helper() {  # helper <name> <want> <bash snippet using the helpers>
  local got
  got="$(DEV_WORKFLOW_ASSUME_WINDOWS=1 "$sh" -c ". '$here/hooks/lib/common.sh'; $3")"
  check "windows: $1" "$got" "$2"
}
helper "C:\\ path" "c:/Users/me/r" "norm_path 'C:\\Users\\me\\r'"
helper "/c/ path (Git Bash)" "c:/Users/me/r" "norm_path '/c/Users/me/r'"
helper "trailing slash" "c:/Users/me/r" "norm_path 'C:/Users/me/r/'"
helper "rel, drive case differs" "build/x" "rel_path \"\$(norm_path 'C:/Users/me/r')\" \"\$(norm_path 'c:\\Users\\me\\r\\build\\x')\""
helper "rel, git bash root" "build/x" "rel_path \"\$(norm_path '/c/Users/me/r')\" \"\$(norm_path 'C:\\Users\\me\\r\\build\\x')\""
helper "rel, outside" "" "rel_path \"\$(norm_path 'C:/Users/me/r')\" \"\$(norm_path 'D:/r/build/x')\""
got="$("$sh" -c ". '$here/hooks/lib/common.sh'; norm_path 'a\\b'")"
check "not windows: backslash kept" "$got" 'a\b'

# format: fake formatters upper-case the file
bin="$tmp/bin"; mkdir -p "$bin"
printf '#!/usr/bin/env bash\ntr a-z A-Z < "$1" > "$1.tmp" && mv "$1.tmp" "$1"\n' > "$bin/tr-upper"
chmod +x "$bin/tr-upper"
cp "$bin/tr-upper" "$repo/.venv/Scripts/tr-upper.exe"
fmt() {  # fmt <name> <relative path> <expected content> [env...]
  local name="$1" rel="$2" want="$3"; shift 3
  printf 'abc\n' > "$repo/$rel"
  printf '{"tool_input":{"file_path":"%s"}}' "$repo/$rel" |
    env PATH="$bin:$PATH" CLAUDE_PROJECT_DIR="$repo" "$@" "$sh" "$here/hooks/format.sh"
  check "format $name (exit $?)" "$(cat "$repo/$rel")" "$want"
}
fmt "by extension" a.txt ABC
fmt "format_skip" vendor/b.txt abc
fmt "no formatter for extension" c.md abc
fmt ".venv/bin falls back to .venv/Scripts/*.exe" d.dat ABC
fmt "formatter missing" e.txt abc PATH="/usr/bin:/bin"

if grep -n '\bjq\b' "$here"/hooks/*.sh "$here"/hooks/lib/*.sh | grep -v '^[^:]*:[0-9]*:#' >/dev/null; then
  check "hooks call jq" yes no
else
  check "hooks call jq" no no
fi

[ "$fails" = 0 ]
