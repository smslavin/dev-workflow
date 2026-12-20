#!/usr/bin/env bash
# Healthy output ends with VERIFY OK. Needs bash, jq and the claude CLI.
set -euo pipefail
cd "$(dirname "$0")/.."

echo "== shell syntax"
for f in hooks/*.sh tests/*.sh scripts/*.sh; do bash -n "$f"; done
echo "== json"
for f in .claude-plugin/*.json hooks/hooks.json skills/*/templates/*.json; do jq empty "$f"; done
echo "== hook cases (tests/hooks.sh)"
bash tests/hooks.sh
echo "== claude plugin validate"
claude plugin validate . --strict

echo "VERIFY OK"
