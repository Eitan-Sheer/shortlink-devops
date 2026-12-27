#!/usr/bin/env bash
# Prepares an Ubuntu 24.04 host to run shortlink as a systemd service.
# Idempotent: safe to run more than once.
set -euo pipefail

APP_USER="shortlink"
APP_DIR="/opt/shortlink"
REPO_URL="${REPO_URL:-https://github.com/Eitan-Sheer/shortlink-devops.git}"

log() { printf '%s [bootstrap] %s\n' "$(date --iso-8601=seconds)" "$*"; }

require_root() {
  if [[ "$(id -u)" -ne 0 ]]; then
    echo "run as root (sudo)" >&2
    exit 1
  fi
}

install_packages() {
  log "installing system packages"
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -qq
  apt-get install -y -qq git curl nginx postgresql postgresql-contrib
}

install_uv() {
  if command -v uv >/dev/null 2>&1; then
    log "uv already installed"
    return
  fi
  log "installing uv"
  curl -LsSf https://astral.sh/uv/install.sh | env UV_INSTALL_DIR=/usr/local/bin sh
}

create_user() {
  if id "$APP_USER" >/dev/null 2>&1; then
    log "user $APP_USER exists"
  else
    log "creating system user $APP_USER"
    useradd --system --create-home --home-dir "$APP_DIR" --shell /usr/sbin/nologin "$APP_USER"
  fi
}

fetch_code() {
  if [[ -d "$APP_DIR/src/.git" ]]; then
    log "updating repository"
    git -c safe.directory="$APP_DIR/src" -C "$APP_DIR/src" pull --ff-only
  else
    log "cloning repository"
    git clone "$REPO_URL" "$APP_DIR/src"
  fi
  chown -R "$APP_USER:$APP_USER" "$APP_DIR"
}

sync_dependencies() {
  log "syncing python dependencies"
  sudo -u "$APP_USER" -H bash -c "cd $APP_DIR/src && uv sync --frozen --no-dev"
}

main() {
  require_root
  install_packages
  install_uv
  create_user
  fetch_code
  sync_dependencies
  log "done - next step: create the database and the systemd unit"
}

main "$@"