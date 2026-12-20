#!/usr/bin/env bash
# Regenerates the documentation screenshots in docs/screenshots from the real app UI.
# Uses fullscreen so the UI shots are exactly the display size (expected 1920x1080).
# Usage: DISPLAY=:0 scripts/capture_shots.sh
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

mkdir -p "$ROOT/docs/screenshots"
exec "${GODOT[@]}" --path "$ROOT" --fullscreen -s res://scripts/capture_shots.gd -- --skip-tour --out="$ROOT/docs/screenshots"
