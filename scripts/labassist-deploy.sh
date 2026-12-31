#!/bin/bash
set -euo pipefail

STORAGE="labassiststate44d80e79"
CONTAINER="artifacts"
BASE="/opt/labassist-deploy"
RELEASES="$BASE/releases"
STAGING="$BASE/staging"
NGINX_CONFIG="/etc/nginx/sites-available/labassist"

mkdir -p "$RELEASES" "$STAGING"

exec 9>/run/lock/labassist-deploy.lock
if ! flock -n 9; then
  echo "Another deployment is already in progress."
  exit 75
fi

WORKDIR=$(mktemp -d "$STAGING/run.XXXXXX")
trap 'unset TOKEN; rm -rf "$WORKDIR"' EXIT

echo "Checking Azure Blob Storage for a new release..."

TOKEN=$(curl -fsS -H Metadata:true \
  "http://169.254.169.254/metadata/identity/oauth2/token?api-version=2018-02-01&resource=https%3A%2F%2Fstorage.azure.com%2F" \
  | python3 -c "import sys,json; print(json.load(sys.stdin)['access_token'])")

BLOB="https://$STORAGE.blob.core.windows.net/$CONTAINER"

curl -fsS -H "Authorization: Bearer $TOKEN" \
  -H "x-ms-version: 2023-11-03" \
  "$BLOB/latest.txt" -o "$WORKDIR/latest.txt"

read -r VERSION BUILD_ID EXTRA < "$WORKDIR/latest.txt"

if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "Invalid release version."
  exit 1
fi
if [[ -n "$EXTRA" || ( -n "$BUILD_ID" && ! "$BUILD_ID" =~ ^[A-Za-z0-9._-]{1,64}$ ) ]]; then
  echo "Invalid release manifest."
  exit 1
fi
LEGACY_RELEASE=false
if [[ -z "$BUILD_ID" ]]; then
  LEGACY_RELEASE=true
  BUILD_ID="local"
fi

CURRENT_ROOT=$(awk '/^[[:space:]]*root[[:space:]]+/ {gsub(";","",$2); print $2; exit}' "$NGINX_CONFIG")
if [[ -z "$CURRENT_ROOT" ]]; then
  echo "Could not find the current Nginx document root."
  exit 1
fi

CURRENT_VERSION=""
CURRENT_BUILD=""
if [[ -f "$CURRENT_ROOT/version.json" ]]; then
  read -r CURRENT_VERSION CURRENT_BUILD < <(python3 - "$CURRENT_ROOT/version.json" <<'PY'
import json, sys
with open(sys.argv[1], encoding="utf-8") as release_file:
    release = json.load(release_file)
print(release.get("version", ""), release.get("build", ""))
PY
  )
fi
if [[ "$VERSION" == "$CURRENT_VERSION" && "$BUILD_ID" == "$CURRENT_BUILD" ]]; then
  echo "Release $VERSION ($BUILD_ID) is already deployed."
  exit 0
fi

if [[ "$LEGACY_RELEASE" == true ]]; then
  ZIP="labassist-$VERSION.zip"
  DEST="$RELEASES/$VERSION"
else
  ZIP="labassist-$VERSION-$BUILD_ID.zip"
  DEST="$RELEASES/$VERSION-$BUILD_ID"
fi

for FILE in "$ZIP" "$ZIP.sha256"; do
  curl -fsS -H "Authorization: Bearer $TOKEN" \
    -H "x-ms-version: 2023-11-03" \
    "$BLOB/$FILE" -o "$WORKDIR/$FILE"
done

cd "$WORKDIR"
sha256sum -c "$ZIP.sha256"

NEW_RELEASE=$(mktemp -d "$RELEASES/.release-${VERSION}.XXXXXX")
unzip -oq "$ZIP" -d "$NEW_RELEASE"

if [[ ! -f "$NEW_RELEASE/index.html" || ! -f "$NEW_RELEASE/version.json" || ! -f "$NEW_RELEASE/health.json" ]]; then
  echo "Release validation failed."
  rm -rf "$NEW_RELEASE"
  exit 1
fi

read -r ACTUAL ARTIFACT_BUILD < <(python3 - "$NEW_RELEASE/version.json" <<'PY'
import json, sys
with open(sys.argv[1], encoding="utf-8") as release_file:
    release = json.load(release_file)
print(release.get("version", ""), release.get("build", ""))
PY
)

if [[ "$ACTUAL" != "$VERSION" || ( "$LEGACY_RELEASE" == false && "$ARTIFACT_BUILD" != "$BUILD_ID" ) ]]; then
  echo "Version or build mismatch. Deployment cancelled."
  rm -rf "$NEW_RELEASE"
  exit 1
fi

if [[ -d "$DEST" ]]; then
  EXISTING_BUILD=$(python3 - "$DEST/version.json" <<'PY'
import json, sys
with open(sys.argv[1], encoding="utf-8") as release_file:
    print(json.load(release_file).get("build", ""))
PY
)
  if [[ "$EXISTING_BUILD" != "$ARTIFACT_BUILD" ]]; then
    echo "Refusing to replace an existing release with a different build."
    rm -rf "$NEW_RELEASE"
    exit 1
  fi
  rm -rf "$NEW_RELEASE"
else
  mv "$NEW_RELEASE" "$DEST"
fi

CURRENT_ROOT=$(awk '/^[[:space:]]*root[[:space:]]+/ {gsub(";", "", $2); print $2; exit}' "$NGINX_CONFIG")
if [[ -z "$CURRENT_ROOT" ]]; then
  echo "Could not find the current Nginx document root."
  exit 1
fi

BACKUP="$WORKDIR/labassist-nginx.backup"
cp -a "$NGINX_CONFIG" "$BACKUP"

restore_config() {
  echo "Restoring previous Nginx configuration."
  cp -a "$BACKUP" "$NGINX_CONFIG"
  nginx -t
  systemctl reload nginx
}

sed -i "s|^[[:space:]]*root .*;|    root $DEST;|" "$NGINX_CONFIG"

if ! nginx -t; then
  echo "Nginx configuration failed. Restoring previous configuration."
  restore_config
  exit 1
fi

if ! systemctl reload nginx; then
  echo "Nginx reload failed. Restoring previous configuration."
  restore_config
  exit 1
fi

LIVE_VERSION=$(curl -fsS http://localhost/version.json | python3 -c 'import json,sys; print(json.load(sys.stdin).get("version", ""))' || true)
LIVE_BUILD=$(curl -fsS http://localhost/version.json | python3 -c 'import json,sys; print(json.load(sys.stdin).get("build", ""))' || true)
LIVE_HEALTH=$(curl -fsS http://localhost/health.json | python3 -c 'import json,sys; print(json.load(sys.stdin).get("status", ""))' || true)

if [[ "$LIVE_VERSION" != "$VERSION" || "$LIVE_BUILD" != "$BUILD_ID" || "$LIVE_HEALTH" != "ok" ]]; then
  echo "Live verification failed. Restoring previous configuration."
  restore_config
  exit 1
fi

echo "DEPLOY_OK version=$VERSION build=$ARTIFACT_BUILD"
