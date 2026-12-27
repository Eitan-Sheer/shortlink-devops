#!/usr/bin/env bash
# Dumps the shortlink database and keeps only the newest N backups.
set -euo pipefail

BACKUP_DIR="${BACKUP_DIR:-/var/backups/shortlink}"
KEEP="${KEEP:-7}"
DB_NAME="${DB_NAME:-shortlink}"

mkdir -p "$BACKUP_DIR"
stamp="$(date +%Y%m%d-%H%M%S)"
target="$BACKUP_DIR/$DB_NAME-$stamp.sql.gz"

pg_dump "$DB_NAME" | gzip > "$target"
echo "backup written: $target ($(du -h "$target" | cut -f1))"

# Delete everything except the newest $KEEP files (newest first, skip the first $KEEP)
find "$BACKUP_DIR" -maxdepth 1 -name "$DB_NAME-*.sql.gz" -printf '%T@ %p\n' \
  | sort -rn | tail -n +"$((KEEP + 1))" | cut -d' ' -f2- | xargs -r rm --
echo "retention applied: keeping newest $KEEP backups"