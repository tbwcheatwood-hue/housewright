#!/usr/bin/env bash
# Installs Housewright for the current user. No sudo is needed.
#
#   app files    -> ~/Applications/Housewright
#   command      -> ~/.local/bin/housewright
#   menu entry   -> ~/.local/share/applications/housewright.desktop
#   icons        -> ~/.local/share/icons/hicolor/ (SVG + PNG at 32/48/64/128/256 px)
#   desktop icon -> ~/Desktop/housewright.desktop
#
# The app folder stays outside hidden directories on purpose: the Godot snap
# cannot read hidden folders in $HOME (~/.local, ~/.config, ...).
#
# Usage: packaging/linux/install.sh
# To remove the install later, delete those five paths.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"

if [[ -n "${HOUSEWRIGHT_GODOT:-}" ]]; then
	read -r -a GODOT <<< "$HOUSEWRIGHT_GODOT"
elif [[ -x /snap/bin/godot-4 ]]; then
	GODOT=(/snap/bin/godot-4)
elif command -v godot4 >/dev/null 2>&1; then
	GODOT=(godot4)
elif command -v godot >/dev/null 2>&1; then
	GODOT=(godot)
else
	echo "Housewright needs Godot 4.8 (Forward+). Set HOUSEWRIGHT_GODOT=/path/to/godot and run again." >&2
	exit 1
fi

APP="${HOUSEWRIGHT_APP_DIR:-$HOME/Applications/Housewright}"
BIN_DIR="$HOME/.local/bin"
DESKTOP_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
ICON_ROOT="${XDG_DATA_HOME:-$HOME/.local/share}/icons/hicolor"
ICON_DIR="$ICON_ROOT/scalable/apps"
DESKTOP_SHORTCUT="$(xdg-user-dir DESKTOP 2>/dev/null || true)"
if [[ -z "$DESKTOP_SHORTCUT" || "$DESKTOP_SHORTCUT" == "$HOME" ]]; then
	DESKTOP_SHORTCUT="$HOME/Desktop"
fi

echo "== Copying app files to $APP"
mkdir -p "$APP"
rsync -a --delete \
	--exclude '.godot/' --exclude '.git/' --exclude '.gitignore' \
	--exclude 'docs/perf/logs/' \
	"$ROOT"/ "$APP"/

echo "== Building the import cache for the installed copy"
"${GODOT[@]}" --headless --path "$APP" --import >/dev/null 2>&1 || true

echo "== Installing the command in $BIN_DIR/housewright"
mkdir -p "$BIN_DIR"
cat > "$BIN_DIR/housewright" <<EOF
#!/usr/bin/env bash
# Housewright launcher (installed copy).
exec "$APP/scripts/housewright" "\$@"
EOF
chmod +x "$BIN_DIR/housewright"

echo "== Installing icons and menu entry"
mkdir -p "$ICON_DIR" "$DESKTOP_DIR" "$DESKTOP_SHORTCUT"
install -m 644 "$ROOT/assets/icons/housewright.svg" "$ICON_DIR/housewright.svg"
for size in 32 48 64 128 256; do
	if [[ ! -f "$ROOT/assets/icons/png/housewright-${size}.png" ]]; then
		# Generate the PNG set on the fly if the repo copy is missing.
		"${GODOT[@]}" --headless --path "$ROOT" -s res://scripts/make_icons.gd >/dev/null 2>&1 || true
	fi
	if [[ -f "$ROOT/assets/icons/png/housewright-${size}.png" ]]; then
		mkdir -p "$ICON_ROOT/${size}x${size}/apps"
		install -m 644 "$ROOT/assets/icons/png/housewright-${size}.png" "$ICON_ROOT/${size}x${size}/apps/housewright.png"
	fi
done

write_desktop_file() {
	cat > "$1" <<EOF
[Desktop Entry]
Type=Application
Version=1.0
Name=Housewright
GenericName=Cabin design studio
Comment=Draw it. Walk it. See how it goes together.
Exec=$BIN_DIR/housewright %F
Icon=housewright
Terminal=false
Categories=Graphics;
Keywords=cabin;architecture;floorplan;3d;design;
StartupNotify=true
StartupWMClass=Housewright
EOF
}

write_desktop_file "$DESKTOP_DIR/housewright.desktop"
write_desktop_file "$DESKTOP_SHORTCUT/housewright.desktop"
chmod +x "$DESKTOP_SHORTCUT/housewright.desktop"
if command -v gio >/dev/null 2>&1; then
	gio set "$DESKTOP_SHORTCUT/housewright.desktop" metadata::trusted true >/dev/null 2>&1 || true
fi
if command -v update-desktop-database >/dev/null 2>&1; then
	update-desktop-database "$DESKTOP_DIR" >/dev/null 2>&1 || true
fi
if command -v gtk-update-icon-cache >/dev/null 2>&1; then
	gtk-update-icon-cache -f -t "$ICON_ROOT" >/dev/null 2>&1 || true
fi

if command -v desktop-file-validate >/dev/null 2>&1; then
	desktop-file-validate "$DESKTOP_DIR/housewright.desktop" || true
fi

echo "Installed:"
echo "  app     $APP"
echo "  command $BIN_DIR/housewright"
echo "  menu    $DESKTOP_DIR/housewright.desktop"
echo "  icons   $ICON_ROOT (theme name: housewright)"
echo "  desktop $DESKTOP_SHORTCUT/housewright.desktop"
echo "Start it from the desktop icon, the applications menu, or with: housewright"
