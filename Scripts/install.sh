#!/bin/bash
# Build the current checkout and install it to /Applications (also updates an existing install).
set -euo pipefail

cd "$(dirname "$0")/.."
NEW=".build/procwatch.app"
DEST="/Applications/ProcWatch.app"

./Scripts/package-app.sh

# Quit the running copy, if any, and wait until it's gone.
osascript -e 'quit app id "com.procwatch.app"' >/dev/null 2>&1 || true
for _ in 1 2 3 4 5 6 7 8 9 10; do
  pgrep -x ProcWatchApp >/dev/null || break
  sleep 0.5
done
if pgrep -x ProcWatchApp >/dev/null; then
  echo "ProcWatch is still running. Quit it and run this again." >&2
  exit 1
fi

# Copy next to the old app first, so a failed copy leaves the old one in place.
rm -rf "$DEST.new"
ditto "$NEW" "$DEST.new"
rm -rf "$DEST"
mv "$DEST.new" "$DEST"

open "$DEST"
echo "Installed $(git rev-parse --short HEAD) from $(git branch --show-current || true) to $DEST"
