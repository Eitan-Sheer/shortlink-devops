#!/usr/bin/env bash
# Polls an endpoint until it returns HTTP 200 or the retry budget is exhausted.
# Usage: ./scripts/healthcheck.sh http://localhost:8000/readyz [retries] [sleep_seconds]
set -euo pipefail

URL="${1:?usage: healthcheck.sh <url> [retries] [sleep_seconds]}"
RETRIES="${2:-30}"
SLEEP="${3:-2}"

for ((attempt = 1; attempt <= RETRIES; attempt++)); do
  status="$(curl -s -o /dev/null -w '%{http_code}' --max-time 3 "$URL" || true)"
  if [[ "$status" == "200" ]]; then
    echo "healthy after $attempt attempt(s): $URL"
    exit 0
  fi
  echo "attempt $attempt/$RETRIES: got '$status', retrying in ${SLEEP}s"
  sleep "$SLEEP"
done

echo "unhealthy: $URL did not return 200 after $RETRIES attempts" >&2
exit 1