#!/usr/bin/env bash
# LabAssist automatic rollback script
# Usage: bash labassist-rollback.sh <version> <build-id> <target-directory>

set -Eeuo pipefail

RELEASES_DIR="/opt/labassist-deploy/releases"
NGINX_SITE="/etc/nginx/sites-available/labassist"
VERSION_URL="http://localhost/version.json"
HEALTH_URL="http://localhost/health.json"

if [[ $# -ne 3 ]]; then
    echo "Usage: $0 <version> <build-id> <target-directory>"
    exit 2
fi

VERSION="$1"
EXPECTED_BUILD="$2"
TARGET_INPUT="$3"

if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "ERROR: Invalid version."
    exit 2
fi

if [[ ! "$EXPECTED_BUILD" =~ ^[A-Za-z0-9._-]{1,64}$ ]]; then
    echo "ERROR: Invalid build ID."
    exit 2
fi

if [[ $EUID -ne 0 ]]; then
    echo "ERROR: Run as root."
    exit 1
fi

if [[ ! -d "$TARGET_INPUT" ]]; then
    echo "ERROR: Target directory does not exist: $TARGET_INPUT"
    exit 1
fi

TARGET="$(realpath -e "$TARGET_INPUT")"
RELEASES_REAL="$(realpath -m "$RELEASES_DIR")"

EXPECTED_RELEASE="$RELEASES_REAL/$VERSION-$EXPECTED_BUILD"

case "$TARGET" in
    /var/www/labassist-v1-backup|/var/www/labassist-v2)
        ;;
    "$EXPECTED_RELEASE")
        ;;
    *)
        echo "ERROR: Rollback target does not match the requested version and build: $TARGET"
        exit 1
        ;;
esac

exec 9>/run/lock/labassist-deploy.lock
if ! flock -n 9; then
    echo "ERROR: Another deployment is in progress."
    exit 75
fi

for file in index.html version.json health.json; do
    if [[ ! -f "$TARGET/$file" ]]; then
        echo "ERROR: Missing $file in $TARGET"
        exit 1
    fi
done

readarray -t RELEASE_INFO < <(
    python3 - "$TARGET/version.json" <<'PY'
import json, sys
with open(sys.argv[1], encoding="utf-8") as f:
    data = json.load(f)
print(data.get("version", ""))
print(data.get("build", ""))
PY
)

FILE_VERSION="${RELEASE_INFO[0]:-}"
FILE_BUILD="${RELEASE_INFO[1]:-}"

if [[ "$FILE_VERSION" != "$VERSION" || "$FILE_BUILD" != "$EXPECTED_BUILD" ]]; then
    echo "ERROR: Target release metadata does not match requested version/build."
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

CURRENT_ROOT=$(awk '/^[[:space:]]*root[[:space:]]+/ {
    gsub(";", "", $2)
    print $2
}' "$NGINX_SITE")

if [[ -z "$CURRENT_ROOT" || ! -f "$CURRENT_ROOT/version.json" ]]; then
    echo "ERROR: Cannot identify the currently configured release."
    exit 1
fi

readarray -t CURRENT_INFO < <(
    python3 - "$CURRENT_ROOT/version.json" <<'PYINFO'
import json, sys
with open(sys.argv[1], encoding="utf-8") as f:
    data = json.load(f)
print(data.get("version", ""))
print(data.get("build", ""))
PYINFO
)

PREVIOUS_VERSION="${CURRENT_INFO[0]:-}"
PREVIOUS_BUILD="${CURRENT_INFO[1]:-}"

if [[ -z "$PREVIOUS_VERSION" || -z "$PREVIOUS_BUILD" ]]; then
    echo "ERROR: Current release metadata is invalid."
    exit 1
fi

BACKUP=$(mktemp "${NGINX_SITE}.before-rollback.XXXXXX")
cp -a "$NGINX_SITE" "$BACKUP"

RECOVERY_ACTIVE=true

restore_config() {
    echo "Restoring previous Nginx configuration..."

    if ! cp -a "$BACKUP" "$NGINX_SITE"; then
        echo "CRITICAL: Could not restore the previous Nginx configuration."
        return 1
    fi

    if ! nginx -t; then
        echo "CRITICAL: Restored Nginx configuration failed validation."
        return 1
    fi

    if ! systemctl reload nginx; then
        echo "CRITICAL: Nginx reload failed during recovery."
        return 1
    fi

    sleep 2

    local restored_version restored_build restored_health

    restored_version=$(curl -fsS "$VERSION_URL" |
        python3 -c 'import json,sys; print(json.load(sys.stdin).get("version", ""))' 2>/dev/null) || {
        echo "CRITICAL: Cannot read the restored application version."
        return 1
    }

    restored_build=$(curl -fsS "$VERSION_URL" |
        python3 -c 'import json,sys; print(json.load(sys.stdin).get("build", ""))' 2>/dev/null) || {
        echo "CRITICAL: Cannot read the restored application build."
        return 1
    }

    restored_health=$(curl -fsS "$HEALTH_URL" |
        python3 -c 'import json,sys; print(json.load(sys.stdin).get("status", ""))' 2>/dev/null) || {
        echo "CRITICAL: Cannot verify restored application health."
        return 1
    }

    if [[ "$restored_version" != "$PREVIOUS_VERSION" ||
          "$restored_build" != "$PREVIOUS_BUILD" ||
          "$restored_health" != "ok" ]]; then
        echo "CRITICAL: Previous release recovery verification failed."
        echo "Expected: $PREVIOUS_VERSION / $PREVIOUS_BUILD / ok"
        echo "Actual:   $restored_version / $restored_build / $restored_health"
        return 1
    fi

    echo "RECOVERY_OK version=$restored_version build=$restored_build"
    return 0
}

recovery_failure() {
    echo "ERROR: $1"
    if ! restore_config; then
        echo "CRITICAL: Automatic recovery failed. Manual intervention is required."
    fi
    RECOVERY_ACTIVE=false
    exit 1
}

recover_unexpected_failure() {
    local exit_code=$?
    trap - ERR
    set +e

    if [[ "${RECOVERY_ACTIVE:-false}" == true ]]; then
        echo "ERROR: Unexpected failure during rollback."
        if ! restore_config; then
            echo "CRITICAL: Automatic recovery failed. Manual intervention is required."
        fi
        RECOVERY_ACTIVE=false
    fi

    exit "$exit_code"
}

trap recover_unexpected_failure ERR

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
    recovery_failure "Could not update the Nginx root directive."
fi

if ! nginx -t; then
    recovery_failure "Nginx configuration test failed."
fi

if ! systemctl reload nginx; then
    recovery_failure "Nginx reload failed."
fi

LIVE_VERSION="$(curl -fsS "$VERSION_URL" |
    python3 -c 'import json,sys; print(json.load(sys.stdin).get("version", ""))' || true)"

LIVE_BUILD="$(curl -fsS "$VERSION_URL" |
    python3 -c 'import json,sys; print(json.load(sys.stdin).get("build", ""))' || true)"

LIVE_HEALTH="$(curl -fsS "$HEALTH_URL" |
    python3 -c 'import json,sys; print(json.load(sys.stdin).get("status", ""))' || true)"

if [[ "$LIVE_VERSION" != "$VERSION" ||
      "$LIVE_BUILD" != "$EXPECTED_BUILD" ||
      "$LIVE_HEALTH" != "ok" ]]; then
    recovery_failure "Rollback verification failed."
fi

RECOVERY_ACTIVE=false
trap - ERR

echo "ROLLBACK_OK version=$VERSION build=$FILE_BUILD"
echo "ROLLBACK_TARGET=$TARGET"
echo "SUCCESS: LabAssist is serving version $VERSION."
echo "Health: $LIVE_HEALTH"
echo "Previous Nginx configuration backup: $BACKUP"
echo "Deployment timer was not modified."
