# Deployment Runbook: systemd + PostgreSQL + Nginx (Ubuntu 24.04)

## 1. Prerequisites & Database Setup
```bash
sudo apt update && sudo apt install -y postgresql postgresql-contrib nginx
sudo systemctl enable --now postgresql

DB_PASS="$(openssl rand -hex 16)"
sudo -u postgres psql -c "CREATE USER shortlink WITH PASSWORD '${DB_PASS}';"
sudo -u postgres psql -c "CREATE DATABASE shortlink OWNER shortlink;"
```

## 2. System User & Application Installation
```bash
sudo useradd --system --create-home --home-dir /opt/shortlink --shell /usr/sbin/nologin shortlink
sudo git clone [https://github.com/Eitan-Sheer/shortlink-devops.git](https://github.com/Eitan-Sheer/shortlink-devops.git) /opt/shortlink/src
sudo chown -R shortlink:shortlink /opt/shortlink
sudo install -m 755 "$(command -v uv)" /usr/local/bin/uv
sudo -u shortlink -H bash -c 'cd /opt/shortlink/src && uv sync --frozen --no-dev'
```

## 3. Environment File (Locked Permissions First)
```bash
sudo mkdir -p /etc/shortlink
sudo touch /etc/shortlink/shortlink.env
sudo chown root:shortlink /etc/shortlink/shortlink.env
sudo chmod 640 /etc/shortlink/shortlink.env
sudo tee /etc/shortlink/shortlink.env > /dev/null << EOF
DATABASE_URL=postgresql+psycopg://shortlink:<DB_PASS>@127.0.0.1:5432/shortlink
APP_VERSION=0.1.0-systemd
BASE_URL=http://localhost
LOG_LEVEL=INFO
EOF
```

## 4. Hardened systemd Unit (`/etc/systemd/system/shortlink.service`)
Key hardening directives: `User=shortlink`, `NoNewPrivileges=true`, `ProtectSystem=strict`, `ProtectHome=true`, `PrivateTmp=true`, `ReadWritePaths=/opt/shortlink`, `Restart=on-failure`, `RestartSec=3`.

```bash
sudo systemctl daemon-reload
sudo systemctl enable --now shortlink
systemctl status shortlink --no-pager
```

## 5. Nginx Reverse Proxy (`/etc/nginx/sites-available/shortlink`)
Proxies port `80` to `http://127.0.0.1:8000` with `Host`, `X-Real-IP`, `X-Forwarded-For`, and `X-Forwarded-Proto` headers.

```bash
sudo rm -f /etc/nginx/sites-enabled/default
sudo ln -sf /etc/nginx/sites-available/shortlink /etc/nginx/sites-enabled/shortlink
sudo nginx -t && sudo systemctl enable --now nginx && sudo systemctl reload nginx
```

> **Note:** Always prefer `systemctl reload nginx` over `restart` in production to apply config changes without dropping active connections.

## 6. Verification & Scheduled Backups
```bash
systemctl is-active shortlink nginx postgresql
curl -si http://localhost/version
curl -si http://localhost/readyz
```
Daily backups run via `/etc/cron.d/shortlink-backup` (`15 2 * * * postgres /usr/local/bin/shortlink-backup >> /var/log/shortlink-backup.log 2>&1`) with weekly rotation configured in `/etc/logrotate.d/shortlink`.
