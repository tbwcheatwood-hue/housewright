#!/usr/bin/env bash
# Regenerates the template gallery thumbnails in assets/thumbnails from the real renderer.
# Usage: DISPLAY=:0 scripts/render_thumbnails.sh [--only=id,id] [--out=<dir>]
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
	echo "Housewright needs Godot 4.8 (Forward+)." >&2
	exit 1
fi

mkdir -p "$ROOT/assets/thumbnails"
"${GODOT[@]}" --path "$ROOT" -s res://scripts/render_thumbnails.gd -- "$@"
