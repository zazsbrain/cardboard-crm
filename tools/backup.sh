#!/usr/bin/env bash
# Timestamped backup of the data folder with a SHA-256 list. Read-only on the live data.
# Usage: bash tools/backup.sh [backup_dir]      (default: ./backups, which git ignores)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DATA="$(php -r 'require "'"$ROOT"'/src/bootstrap.php"; echo cfg()["data_dir"];')"
DEST="${1:-$ROOT/backups}"
TS="$(date +%Y%m%d_%H%M%S)"
mkdir -p "$DEST"
ARCHIVE="$DEST/crm_data_$TS.tar.gz"
tar -czf "$ARCHIVE" -C "$DATA" --exclude='.*.lock' .
sha256sum "$ARCHIVE" > "$ARCHIVE.sha256"
(cd "$DATA" && find . -type f -name '*.json' -print0 | sort -z | xargs -0 -r sha256sum) > "$DEST/crm_data_$TS.files.sha256"
echo "$ARCHIVE"
