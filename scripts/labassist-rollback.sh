#!/usr/bin/env bash
# LabAssist manual rollback script
# Usage: sudo bash labassist-rollback.sh <version> <build-id>

set -Eeuo pipefail

RELEASES_DIR="/opt/labassist-deploy/releases"
NGINX_SITE="/etc/nginx/sites-available/labassist"
VERSION_URL="http://localhost/version.json"
HEALTH_URL="http://localhost/health.json"

if [[ $# -ne 2 || ! "$1" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ || ! "$2" =~ ^[A-Za-z0-9._-]{1,64}$ ]]; then
    echo "Usage: sudo bash $0 <version> <build-id>"
    exit 2
fi

VERSION="$1"
EXPECTED_BUILD="$2"

if [[ $EUID -ne 0 ]]; then
    echo "ERROR: Run with sudo."
    exit 1
fi

exec 9>/run/lock/labassist-deploy.lock
if ! flock -n 9; then
    echo "ERROR: Another deployment is in progress."
    exit 75
fi

if [[ "$EXPECTED_BUILD" == "local" ]]; then
    TARGET="$RELEASES_DIR/$VERSION"
else
    TARGET="$RELEASES_DIR/$VERSION-$EXPECTED_BUILD"
fi

if [[ ! -f "$TARGET/index.html" || ! -f "$TARGET/version.json" || ! -f "$TARGET/health.json" ]]; then
    echo "ERROR: Incomplete release directory: $TARGET"
    exit 1
fi

FILE_VERSION="$(python3 - "$TARGET/version.json" <<'PY'
import json, sys
with open(sys.argv[1], encoding="utf-8") as f:
    print(json.load(f).get("version", ""))
PY
)"
FILE_BUILD="$(python3 - "$TARGET/version.json" <<'PY'
import json, sys
with open(sys.argv[1], encoding="utf-8") as f:
    print(json.load(f).get("build", ""))
PY
)"

if [[ "$FILE_VERSION" != "$VERSION" ]]; then
    echo "ERROR: Release version mismatch."
    exit 1
fi

if [[ "$FILE_BUILD" != "$EXPECTED_BUILD" ]]; then
    echo "ERROR: Release build ID mismatch."
    exit 1
fi

if [[ ! -f "$NGINX_SITE" ]]; then
    echo "ERROR: Missing Nginx configuration."
    exit 1
fi

if [[ "$(grep -Ec '^[[:space:]]*root[[:space:]]+[^;]+;' "$NGINX_SITE")" -ne 1 ]]; then
    echo "ERROR: Expected exactly one Nginx root directive."
    exit 1
fi

BACKUP="${NGINX_SITE}.before-rollback.$(date +%Y%m%d-%H%M%S)"
cp -a "$NGINX_SITE" "$BACKUP"

restore_config() {
    echo "Restoring previous Nginx configuration..."
    cp -a "$BACKUP" "$NGINX_SITE"
    nginx -t
    systemctl reload nginx
}

if ! python3 - "$NGINX_SITE" "$TARGET" <<'PY'
import re, sys
from pathlib import Path

path = Path(sys.argv[1])
content = path.read_text(encoding="utf-8")
updated, count = re.subn(
    r"(?m)^([ \t]*)root[ \t]+[^;]+;",
    lambda match: f"{match.group(1)}root {sys.argv[2]};",
    content,
    count=1
)
if count != 1:
    raise SystemExit("Could not update exactly one root directive.")
path.write_text(updated, encoding="utf-8")
PY
then
    restore_config
    exit 1
fi

if ! nginx -t; then
    echo "ERROR: Nginx configuration test failed."
    restore_config
    exit 1
fi

if ! systemctl reload nginx; then
    echo "ERROR: Nginx reload failed."
    restore_config
    exit 1
fi

LIVE_VERSION="$(curl -fsS "$VERSION_URL" |
    python3 -c 'import json,sys; print(json.load(sys.stdin).get("version", ""))' || true)"

LIVE_BUILD="$(curl -fsS "$VERSION_URL" |
    python3 -c 'import json,sys; print(json.load(sys.stdin).get("build", ""))' || true)"

LIVE_HEALTH="$(curl -fsS "$HEALTH_URL" |
    python3 -c 'import json,sys; print(json.load(sys.stdin).get("status", ""))' || true)"

if [[ "$LIVE_VERSION" != "$VERSION" || "$LIVE_BUILD" != "$EXPECTED_BUILD" || "$LIVE_HEALTH" != "ok" ]]; then
    echo "ERROR: Rollback verification failed."
    restore_config
    exit 1
fi

echo "ROLLBACK_OK version=$VERSION build=$FILE_BUILD"
echo "SUCCESS: LabAssist is serving version $VERSION."
echo "Health: $LIVE_HEALTH"
echo "Previous Nginx configuration: $BACKUP"
echo "Deployment timer was not modified."
