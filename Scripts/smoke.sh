#!/bin/bash
# Opens an app bundle on throwaway data and waits for its command line to get an answer from it.
# Usage: Scripts/smoke.sh <bundle>
set -euo pipefail
app=${1:?bundle}/Contents
GOLFIV_DATA=$(mktemp -d "${TMPDIR:-/tmp}/Golf-Test-XXXXXX")
export GOLFIV_DATA
"$app/MacOS/GolfApp" &
opened=$!
trap 'kill "$opened" 2>/dev/null || true; rm -rf "$GOLFIV_DATA"' EXIT
for _ in {1..60}; do
  kill -0 "$opened" || { echo "L’app s’est fermée au démarrage." >&2; exit 1; }
  if "$app/Helpers/golfiv" status 2>/dev/null; then exit 0; fi
  sleep 2
done
echo "L’app n’a pas répondu en deux minutes." >&2
exit 1
