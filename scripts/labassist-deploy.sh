#!/usr/bin/env bash
set -Eeuo pipefail

BASE="/opt/labassist-deploy"
RELEASES="$BASE/releases"
STAGING="$BASE/staging"
NGINX_CONFIG="/etc/nginx/sites-available/labassist"

if [[ $EUID -ne 0 ]]; then
  echo "ERROR: Run this script using sudo."
  exit 1
fi

if [[ $# -ne 4 ]]; then
  echo "Usage: $0 <zip-file> <checksum-file> <version> <build-id>"
  exit 1
fi

ZIP_INPUT="$1"
CHECKSUM_INPUT="$2"
VERSION="$3"
BUILD_ID="$4"

if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] ||
   [[ ! "$BUILD_ID" =~ ^[A-Za-z0-9._-]{1,64}$ ]]; then
  echo "ERROR: Invalid release version or build ID."
  exit 1
fi

if [[ "$VERSION" == "2.0.1" ]]; then
  echo "ERROR: Production deployment of version 2.0.1 is blocked."
  exit 1
fi

EXPECTED_ZIP="labassist-${VERSION}-${BUILD_ID}.zip"

if [[ "$(basename "$ZIP_INPUT")" != "$EXPECTED_ZIP" ]] ||
   [[ "$(basename "$CHECKSUM_INPUT")" != "$EXPECTED_ZIP.sha256" ]]; then
  echo "ERROR: ZIP or checksum filename does not match the requested release."
  exit 1
fi

[[ -f "$ZIP_INPUT" && -f "$CHECKSUM_INPUT" ]] || {
  echo "ERROR: ZIP or checksum file is missing."
  exit 1
}

mkdir -p "$RELEASES" "$STAGING"

exec 9>/run/lock/labassist-deploy.lock
if ! flock -n 9; then
  echo "Another deployment is already in progress."
  exit 75
fi

WORKDIR=$(mktemp -d "$STAGING/run.XXXXXX")
NEW_RELEASE=""

cleanup() {
  [[ -n "$NEW_RELEASE" && -d "$NEW_RELEASE" ]] && rm -rf -- "$NEW_RELEASE"
  rm -rf -- "$WORKDIR"
}
trap cleanup EXIT

ZIP_FILE="$WORKDIR/$EXPECTED_ZIP"
CHECKSUM_FILE="$WORKDIR/$EXPECTED_ZIP.sha256"

cp -- "$ZIP_INPUT" "$ZIP_FILE"
cp -- "$CHECKSUM_INPUT" "$CHECKSUM_FILE"

(
  cd "$WORKDIR"
  sha256sum --check --strict "$EXPECTED_ZIP.sha256"
)

if [[ ! -f "$NGINX_CONFIG" ]]; then
  echo "ERROR: Nginx site configuration not found."
  exit 1
fi

mapfile -t ROOTS < <(
  awk '/^[[:space:]]*root[[:space:]]+/ {
    gsub(";", "", $2)
    print $2
  }' "$NGINX_CONFIG"
)

if [[ "${#ROOTS[@]}" -ne 1 ]]; then
  echo "ERROR: Expected exactly one Nginx document root."
  exit 1
fi

CURRENT_ROOT="${ROOTS[0]}"
if [[ ! -f "$CURRENT_ROOT/version.json" ]]; then
  echo "ERROR: Current production release metadata is missing."
  exit 1
fi

read -r CURRENT_VERSION CURRENT_BUILD < <(
  python3 - "$CURRENT_ROOT/version.json" <<'PY'
import json, sys
with open(sys.argv[1], encoding="utf-8") as f:
    data = json.load(f)
print(data.get("version", ""), data.get("build", ""))
PY
)
if [[ -z "$CURRENT_VERSION" || -z "$CURRENT_BUILD" ]]; then
  echo "ERROR: Current production version/build metadata is invalid."
  exit 1
fi

CURRENT_LIVE_VERSION=$(curl -fsS http://localhost/version.json |
  python3 -c 'import json,sys; print(json.load(sys.stdin).get("version", ""))')
CURRENT_LIVE_BUILD=$(curl -fsS http://localhost/version.json |
  python3 -c 'import json,sys; print(json.load(sys.stdin).get("build", ""))')
CURRENT_LIVE_HEALTH=$(curl -fsS http://localhost/health.json |
  python3 -c 'import json,sys; print(json.load(sys.stdin).get("status", ""))')

if [[ "$CURRENT_LIVE_VERSION" != "$CURRENT_VERSION" ||
      "$CURRENT_LIVE_BUILD" != "$CURRENT_BUILD" ||
      "$CURRENT_LIVE_HEALTH" != "ok" ]]; then
  echo "ERROR: Current production release is not healthy. Deployment cancelled."
  exit 1
fi

if [[ "$VERSION" == "$CURRENT_VERSION" && "$BUILD_ID" == "$CURRENT_BUILD" ]]; then
  echo "Release $VERSION ($BUILD_ID) is already deployed."
  exit 0
fi

DEST="$RELEASES/$VERSION-$BUILD_ID"

NEW_RELEASE=$(mktemp -d "$RELEASES/.release-${VERSION}.XXXXXX")
unzip -oq "$ZIP_FILE" -d "$NEW_RELEASE"

for REQUIRED_FILE in index.html version.json health.json; do
  if [[ ! -f "$NEW_RELEASE/$REQUIRED_FILE" ]]; then
    echo "ERROR: Release is missing $REQUIRED_FILE."
    exit 1
  fi
done

read -r ARTIFACT_VERSION ARTIFACT_BUILD < <(
  python3 - "$NEW_RELEASE/version.json" <<'PY'
import json, sys
with open(sys.argv[1], encoding="utf-8") as f:
    data = json.load(f)
print(data.get("version", ""), data.get("build", ""))
PY
)

if [[ "$ARTIFACT_VERSION" != "$VERSION" || "$ARTIFACT_BUILD" != "$BUILD_ID" ]]; then
  echo "ERROR: Release metadata does not match requested version/build."
  exit 1
fi

if [[ -d "$DEST" ]]; then
  EXISTING_BUILD=$(python3 - "$DEST/version.json" <<'PY'
import json, sys
with open(sys.argv[1], encoding="utf-8") as f:
    print(json.load(f).get("build", ""))
PY
)
  if [[ "$EXISTING_BUILD" != "$BUILD_ID" ]]; then
    echo "ERROR: Refusing to replace an existing release with a different build."
    exit 1
  fi
  rm -rf -- "$NEW_RELEASE"
  NEW_RELEASE=""
else
  mv -- "$NEW_RELEASE" "$DEST"
  NEW_RELEASE=""
fi

BACKUP="$WORKDIR/labassist-nginx.backup"
cp -a "$NGINX_CONFIG" "$BACKUP"

RECOVERY_ACTIVE=true

restore_previous_release() {
  local recovery_ok=true
  set +e

  echo "RECOVERY: Restoring previous Nginx configuration."

  cp -a "$BACKUP" "$NGINX_CONFIG" || recovery_ok=false
  nginx -t || recovery_ok=false
  systemctl reload nginx || recovery_ok=false

  local restored_version=""
  local restored_build=""
  local restored_health=""

  restored_version=$(curl -fsS http://localhost/version.json 2>/dev/null |
    python3 -c 'import json,sys; print(json.load(sys.stdin).get("version", ""))' 2>/dev/null) || recovery_ok=false

  restored_build=$(curl -fsS http://localhost/version.json 2>/dev/null |
    python3 -c 'import json,sys; print(json.load(sys.stdin).get("build", ""))' 2>/dev/null) || recovery_ok=false

  restored_health=$(curl -fsS http://localhost/health.json 2>/dev/null |
    python3 -c 'import json,sys; print(json.load(sys.stdin).get("status", ""))' 2>/dev/null) || recovery_ok=false

  if [[ "$restored_version" != "$CURRENT_VERSION" ||
        "$restored_build" != "$CURRENT_BUILD" ||
        "$restored_health" != "ok" ]]; then
    recovery_ok=false
  fi

  if [[ "$recovery_ok" == true ]]; then
    RECOVERY_ACTIVE=false
    echo "RECOVERY_OK version=$CURRENT_VERSION build=$CURRENT_BUILD"
    return 0
  fi

  echo "CRITICAL: Previous release recovery could not be verified."
  return 1
}

handle_unexpected_failure() {
  local exit_code=$?
  trap - ERR
  set +e

  if [[ "$RECOVERY_ACTIVE" == true ]]; then
    restore_previous_release || exit_code=1
  fi

  exit "$exit_code"
}

trap handle_unexpected_failure ERR

deployment_failed() {
  local message="$1"
  echo "ERROR: $message"

  if [[ "$RECOVERY_ACTIVE" == true ]]; then
    restore_previous_release || {
      echo "CRITICAL: Automatic recovery failed."
      exit 1
    }
  fi

  exit 1
}

if ! sed -i "s|^[[:space:]]*root .*;|    root $DEST;|" "$NGINX_CONFIG"; then
  deployment_failed "Could not update the Nginx document root."
fi

if ! nginx -t; then
  deployment_failed "Nginx configuration validation failed."
fi

if ! systemctl reload nginx; then
  deployment_failed "Nginx reload failed."
fi

LIVE_VERSION=$(curl -fsS http://localhost/version.json |
  python3 -c 'import json,sys; print(json.load(sys.stdin).get("version", ""))' || true)
LIVE_BUILD=$(curl -fsS http://localhost/version.json |
  python3 -c 'import json,sys; print(json.load(sys.stdin).get("build", ""))' || true)
LIVE_HEALTH=$(curl -fsS http://localhost/health.json |
  python3 -c 'import json,sys; print(json.load(sys.stdin).get("status", ""))' || true)

if [[ "$LIVE_VERSION" != "$VERSION" ||
      "$LIVE_BUILD" != "$BUILD_ID" ||
      "$LIVE_HEALTH" != "ok" ]]; then
  deployment_failed "Live deployment verification failed."
fi

RECOVERY_ACTIVE=false
trap - ERR

echo "DEPLOY_OK version=$VERSION build=$BUILD_ID"
