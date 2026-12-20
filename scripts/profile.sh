#!/usr/bin/env bash
# Runs the Housewright render benchmark for every graphics preset and resolution.
# Results go to docs/perf/perf-<preset>-<width>x<height>.json (one JSON per run).
# Needs a rendering display (DISPLAY=:0 or Wayland); takes roughly 2-3 minutes in total.
# Usage: scripts/profile.sh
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

OUT="$ROOT/docs/perf"
LOGS="$OUT/logs"
mkdir -p "$LOGS"

for preset in edit showcase capture; do
	for res in 1920x1080 2560x1440 3840x2160; do
		w="${res%x*}"
		h="${res#*x}"
		out="$OUT/perf-${preset}-${res}.json"
		log="$LOGS/perf-${preset}-${res}.log"
		echo "== ${preset} @ ${res} =="
		"${GODOT[@]}" --path "$ROOT" --resolution 640x400 -s res://scripts/profile.gd -- \
			--preset="$preset" --width="$w" --height="$h" --hold=1.8 --settle=0.9 --out="$out" >"$log" 2>&1
		if [[ ! -s "$out" ]]; then
			echo "Benchmark failed for ${preset} @ ${res}. See $log" >&2
			tail -20 "$log" >&2 || true
			exit 1
		fi
		python3 - "$out" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
print("   %s %s  p50=%.2fms p95=%.2fms p99=%.2fms  avg=%.1f fps  frames=%d vram=%sMB viewport=%s" % (
    d["preset"], "x".join(map(str, d["requested_render_size"])), d["frame_ms_p50"], d["frame_ms_p95"],
    d["frame_ms_p99"], d["fps_avg"], d["frames_measured"], d["vram_mb"], d["viewport"]))
PY
	done
done
echo "Benchmarks complete. JSON in $OUT"
