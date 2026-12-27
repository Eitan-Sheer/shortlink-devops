#!/usr/bin/env bash
# Prints an operational health summary for the shortlink stack.
# Exits 0 only if all services are active and /readyz returns HTTP 200.
set -euo pipefail

READY_URL="${READY_URL:-http://localhost/readyz}"
services=(shortlink nginx postgresql)
paths=(/opt /var/lib/postgresql)

exit_code=0

echo "=== Services ==="
for svc in "${services[@]}"; do
  state="$(systemctl is-active "$svc" 2>/dev/null || true)"
  state="${state:-unknown}"
  printf '%-12s %s\n' "${svc}:" "$state"
  if [[ "$state" != "active" ]]; then
    exit_code=1
  fi
done

echo ""
echo "=== Readiness ==="
response="$(curl -sS --max-time 3 -w '\n%{http_code}' "$READY_URL" 2>/dev/null || true)"
http_code="${response##*$'\n'}"
http_code="${http_code:-000}"
body="$(printf '%s' "${response%$'\n'*}" | tr '\r\n' ' ' | cut -c1-120)"
printf '%-12s HTTP %s | %s\n' "readyz:" "$http_code" "${body:-no response}"
if [[ "$http_code" != "200" ]]; then
  exit_code=1
fi

echo ""
echo "=== Disk Usage ==="
for dir in "${paths[@]}"; do
  if [[ -r "$dir" ]] && raw_du="$(du -sh "$dir" 2>/dev/null)"; then
    size="${raw_du%%$'\t'*}"
  else
    size="N/A (run with sudo)"
  fi
  fs_usage="$(df -h "$dir" 2>/dev/null | awk 'NR==2 {printf "%s used (%s avail on %s)", $5, $4, $6}' || true)"
  printf '%-22s size=%-10s fs=%s\n' "${dir}:" "$size" "${fs_usage:-unknown}"
done

echo ""
echo "=== Recent Logs (shortlink, last 10 lines) ==="
journalctl -u shortlink -n 10 --no-pager || true

exit "$exit_code"