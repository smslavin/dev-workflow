#!/usr/bin/env bash
# Feeds hook input JSON to both hooks against a throwaway repo and checks the
# exit codes and the formatter's effect. Prints one line per case.
set -uo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
repo="$(mktemp -d)"; trap 'rm -r "$repo"' EXIT
mkdir -p "$repo/.claude" "$repo/build" "$repo/vendor"
fails=0

guard() {  # guard <relative path> <expected exit> [<name>]
  local got
  printf '{"tool_input":{"file_path":"%s"}}' "$repo/$1" |
    CLAUDE_PROJECT_DIR="$repo" bash "$here/hooks/guard-paths.sh" >/dev/null 2>&1
  got=$?
  if [ "$got" = "$2" ]; then echo "ok    guard $1 -> $got ${3:-}"; else echo "FAIL  guard $1 -> $got, want $2 ${3:-}"; fails=$((fails + 1)); fi
}

guard src/a.py 0 "(no workflow.json: allow everything)"
guard build/x 0 "(no workflow.json)"

cat > "$repo/.claude/workflow.json" <<'JSON'
{
  "protected": [{ "path": "build/*", "reason": "generated" }],
  "tests": ["tests/*", "*/README.md"],
  "format": { "txt": "tr-upper" },
  "format_skip": ["vendor/*"]
}
JSON
guard build/x.pdf 2 "(protected)"
guard build/sub/dir/x 2 "(protected, nested)"
guard src/a.py 0
guard tests/test_a.py 0 "(unlocked)"

mkdir -p "$repo/.claude/state"; echo "#5 abc123" > "$repo/.claude/state/tests-locked"
guard tests/test_a.py 2 "(locked)"
guard 03_example/README.md 2 "(locked doc-as-test)"
guard README.md 0 "(top-level README not matched)"
guard src/a.py 0 "(code stays editable while locked)"
rm -r "$repo/.claude/state"

# format: a fake formatter on PATH upper-cases the file
bin="$repo/.bin"; mkdir -p "$bin"
printf '#!/usr/bin/env bash\ntr a-z A-Z < "$1" > "$1.tmp" && mv "$1.tmp" "$1"\n' > "$bin/tr-upper"; chmod +x "$bin/tr-upper"
fmt() {  # fmt <relative path> <expected content>
  printf 'abc\n' > "$repo/$1"
  printf '{"tool_input":{"file_path":"%s"}}' "$repo/$1" |
    PATH="$bin:$PATH" CLAUDE_PROJECT_DIR="$repo" bash "$here/hooks/format.sh"
  local rc=$? got; got="$(cat "$repo/$1")"
  if [ "$rc" = 0 ] && [ "$got" = "$2" ]; then echo "ok    format $1 -> $got"; else echo "FAIL  format $1 -> rc=$rc '$got', want '$2'"; fails=$((fails + 1)); fi
}
fmt a.txt ABC
fmt vendor/b.txt abc
fmt c.md abc
printf '{"tool_input":{"file_path":"%s"}}' "$repo/a.txt" | CLAUDE_PROJECT_DIR="$repo" bash "$here/hooks/format.sh"
echo "ok    format with formatter missing -> exit $?"

[ "$fails" = 0 ]
