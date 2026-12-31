#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 1 ]]; then
  echo "Usage: bash scripts/install-linux-protocol.sh /absolute/path/to/bizflo"
  exit 2
fi

APP_BIN="$(realpath "$1")"
DESKTOP_DIR="$HOME/.local/share/applications"
DESKTOP_FILE="$DESKTOP_DIR/bizflo.desktop"

mkdir -p "$DESKTOP_DIR"
cat > "$DESKTOP_FILE" <<EOF
[Desktop Entry]
Type=Application
Name=BizFlo ERP
Exec=$APP_BIN %u
Terminal=false
NoDisplay=true
MimeType=x-scheme-handler/bizflo;
EOF

chmod 644 "$DESKTOP_FILE"
update-desktop-database "$DESKTOP_DIR" 2>/dev/null || true
xdg-mime default bizflo.desktop x-scheme-handler/bizflo
echo "Registered bizflo:// links for $APP_BIN"
