#!/usr/bin/env bash
# Healthy output ends with VERIFY OK. Needs bash, jq and the claude CLI.
#   scripts/verify.sh          syntax, JSON, hook cases, plugin validation
#   scripts/verify.sh --linux  also the hook cases on Linux with mawk and gawk
#                              (Git for Windows ships gawk), in Docker
set -euo pipefail
cd "$(dirname "$0")/.."

echo "== shell syntax"
for f in hooks/*.sh hooks/lib/*.sh tests/*.sh scripts/*.sh; do bash -n "$f"; done
echo "== json"
for f in .claude-plugin/*.json hooks/hooks.json skills/*/templates/*.json; do jq empty "$f"; done
echo "== hook cases (tests/hooks.sh), bash on PATH"
bash tests/hooks.sh | grep -v '^ok' || true
bash tests/hooks.sh >/dev/null
if [ -x /bin/bash ] && [ "$(/bin/bash -c 'echo $BASH_VERSION')" != "$(bash -c 'echo $BASH_VERSION')" ]; then
  echo "== hook cases, /bin/bash $(/bin/bash -c 'echo $BASH_VERSION')"
  BASH_UNDER_TEST=/bin/bash bash tests/hooks.sh >/dev/null
fi
if [ "${1:-}" = "--linux" ]; then
  echo "== hook cases on Linux: mawk, gawk"
  docker run --rm -v "$PWD":/plugin:ro ubuntu:24.04 bash -c '
    set -e
    apt-get update -qq >/dev/null && apt-get install -y -qq gawk >/dev/null
    for a in mawk gawk; do
      mkdir -p /$a && ln -sf /usr/bin/$a /$a/awk
      PATH=/$a:$PATH bash /plugin/tests/hooks.sh >/tmp/out || { grep FAIL /tmp/out; exit 1; }
      echo "$a: $(grep -c ^ok /tmp/out) ok"
    done'
fi
echo "== claude plugin validate"
claude plugin validate . --strict

echo "VERIFY OK"
