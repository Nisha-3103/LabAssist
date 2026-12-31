#!/usr/bin/env bash
# LabAssist manual rollback script
# Usage: sudo ./labassist-rollback.sh <version>
# Example: sudo ./labassist-rollback.sh 2.0.0

set -Eeuo pipefail

RELEASES_DIR="/opt/labassist-deploy/releases"
NGINX_SITE="/etc/nginx/sites-available/labassist"
VERSION_URL="http://localhost/version.json"

if [[ $# -ne 1 || ! "$1" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "Usage: sudo $0 <version> (example: 2.0.0)"
  exit 2
fi

VERSION="$1"
TARGET="${RELEASES_DIR}/${VERSION}"

if [[ $EUID -ne 0 ]]; then
  echo "Run with sudo."
  exit 1
fi

if [[ ! -f "$NGINX_SITE" ]]; then
  echo "Missing Nginx config: $NGINX_SITE"
  exit 1
fi

if [[ ! -f "${TARGET}/index.html" || ! -f "${TARGET}/version.json" ]]; then
  echo "Release ${VERSION} is not complete at ${TARGET}"
  exit 1
fi

FILE_VERSION="$(python3 - "${TARGET}/version.json" <<'PY'
import json, sys
with open(sys.argv[1], encoding="utf-8") as f:
    print(json.load(f).get("version", ""))
PY
)"

if [[ "$FILE_VERSION" != "$VERSION" ]]; then
  echo "Release folder and version.json do not match."
  exit 1
fi

if ! grep -Eq '^[[:space:]]*root[[:space:]]+[^;]+;' "$NGINX_SITE"; then
  echo "No Nginx root directive found."
  exit 1
fi

BACKUP="${NGINX_SITE}.before-rollback.$(date +%Y%m%d-%H%M%S)"
cp -a "$NGINX_SITE" "$BACKUP"

python3 - "$NGINX_SITE" "$TARGET" <<'PY'
import re, sys
from pathlib import Path

p = Path(sys.argv[1])
text = p.read_text(encoding="utf-8")
new, count = re.subn(
    r"(?m)^([ \t]*)root[ \t]+[^;]+;",
    lambda m: f"{m.group(1)}root {sys.argv[2]};",
    text, count=1
)
if count != 1:
    raise SystemExit("Could not update exactly one root directive.")
p.write_text(new, encoding="utf-8")
PY

restore_config() {
  cp -a "$BACKUP" "$NGINX_SITE"
  nginx -t && systemctl reload nginx
}

if ! nginx -t; then
  echo "Nginx config test failed; restoring previous configuration."
  restore_config
  exit 1
fi

if ! systemctl reload nginx; then
  echo "Nginx reload failed; restoring previous configuration."
  restore_config
  exit 1
fi

LIVE_VERSION="$(curl --fail --silent --show-error "$VERSION_URL" |
  python3 -c 'import json,sys; print(json.load(sys.stdin).get("version", ""))' 2>/dev/null || true)"

if [[ "$LIVE_VERSION" != "$VERSION" ]]; then
  echo "Live version check failed: expected ${VERSION}, got '${LIVE_VERSION}'."
  restore_config
  exit 1
fi

echo "SUCCESS: LabAssist is now serving version ${VERSION}."
echo "Previous Nginx config saved at: ${BACKUP}"
echo "WARNING: This script does not stop labassist-deploy.timer."
echo "The timer may deploy a newer release again."
