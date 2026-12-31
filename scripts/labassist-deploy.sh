#!/bin/bash
set -euo pipefail

STORAGE="labassiststate44d80e79"
CONTAINER="artifacts"
BASE="/opt/labassist-deploy"
RELEASES="$BASE/releases"
STAGING="$BASE/staging"
NGINX_CONFIG="/etc/nginx/sites-available/labassist"

exec 9>/run/lock/labassist-deploy.lock
flock -n 9 || exit 0

echo "Checking Azure Blob Storage for a new release..."

TOKEN=$(curl -fsS -H Metadata:true \
  "http://169.254.169.254/metadata/identity/oauth2/token?api-version=2018-02-01&resource=https%3A%2F%2Fstorage.azure.com%2F" \
  | python3 -c "import sys,json; print(json.load(sys.stdin)['access_token'])")

trap 'unset TOKEN' EXIT

BLOB="https://$STORAGE.blob.core.windows.net/$CONTAINER"

curl -fsS -H "Authorization: Bearer $TOKEN" \
  -H "x-ms-version: 2023-11-03" \
  "$BLOB/latest.txt" -o "$STAGING/latest.txt"

VERSION=$(tr -d '[:space:]' < "$STAGING/latest.txt")

if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "Invalid release version."
  exit 1
fi

CURRENT_ROOT=$(awk '/^[[:space:]]*root[[:space:]]+/ {gsub(";","",$2); print $2; exit}' "$NGINX_CONFIG")

CURRENT=$(python3 -c \
  "import json; print(json.load(open('$CURRENT_ROOT/version.json'))['version'])" \
  2>/dev/null || true)
if [[ "$VERSION" == "$CURRENT" ]]; then
  echo "Release $VERSION is already deployed."
  exit 0
fi

ZIP="labassist-$VERSION.zip"

for FILE in "$ZIP" "$ZIP.sha256"; do
  curl -fsS -H "Authorization: Bearer $TOKEN" \
    -H "x-ms-version: 2023-11-03" \
    "$BLOB/$FILE" -o "$STAGING/$FILE"
done

cd "$STAGING"
sha256sum -c "$ZIP.sha256"

DEST="$RELEASES/$VERSION"
mkdir -p "$DEST"
unzip -oq "$ZIP" -d "$DEST"

if [[ ! -f "$DEST/index.html" || ! -f "$DEST/version.json" ]]; then
  echo "Release validation failed."
  exit 1
fi

ACTUAL=$(python3 -c \
  "import json; print(json.load(open('$DEST/version.json'))['version'])")

if [[ "$ACTUAL" != "$VERSION" ]]; then
  echo "Version mismatch. Deployment cancelled."
  exit 1
fi

cp "$NGINX_CONFIG" "$STAGING/labassist-nginx.backup"

sed -i "s|^[[:space:]]*root .*;|    root $DEST;|" "$NGINX_CONFIG"

if ! nginx -t; then
  echo "Nginx configuration failed. Restoring previous configuration."
  cp "$STAGING/labassist-nginx.backup" "$NGINX_CONFIG"
  exit 1
fi

systemctl reload nginx
echo "Successfully deployed LabAssist $VERSION"
