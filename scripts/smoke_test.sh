#!/usr/bin/env bash
# Housewright headless smoke test: refresh imports and run the full unit test suite.
# Usage: scripts/smoke_test.sh
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"

if [[ -n "${HOUSEWRIGHT_GODOT:-}" ]]; then
	read -r -a GODOT <<< "$HOUSEWRIGHT_GODOT"
elif [[ -x /snap/bin/godot-4 ]]; then
	GODOT=(/snap/bin/godot-4)
elif command -v godot4 >/dev/null 2>&1; then
	GODOT=(godot4)
elif command -v godot >/dev/null 2>&1; then
	GODOT=(godot)
else
	echo "Godot 4.8 was not found. Set HOUSEWRIGHT_GODOT." >&2
	exit 1
fi

echo "== Refreshing imports =="
"${GODOT[@]}" --headless --path "$ROOT" --import >/dev/null 2>&1 || true
echo "== Running tests =="
"${GODOT[@]}" --headless --path "$ROOT" -s res://tests/run_tests.gd
