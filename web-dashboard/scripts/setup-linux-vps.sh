#!/usr/bin/env bash
# Setup otomatis ZS-X Web Dashboard 24/7 sebagai systemd service di VPS Linux (Ubuntu/Debian)
set -euo pipefail

APP_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SERVICE_NAME="zsx-dashboard"
NODE_BIN="$(command -v node || true)"

if [ -z "$NODE_BIN" ]; then
  echo "[ZS-X] Node.js belum terinstal. Menginstal Node.js 22 LTS..."
  curl -fsSL https://deb.nodesource.com/setup_22.x | sudo -E bash -
  sudo apt-get install -y nodejs
  NODE_BIN="$(command -v node)"
fi

if [ ! -f "$APP_DIR/.env" ]; then
  cp "$APP_DIR/.env.example" "$APP_DIR/.env"
  echo "[ZS-X] File $APP_DIR/.env dibuat dari .env.example."
  echo "[ZS-X] WAJIB edit $APP_DIR/.env (ganti ADMIN_PASSWORD & EA_API_KEY), lalu restart service:"
  echo "       sudo systemctl restart $SERVICE_NAME"
fi

SERVICE_FILE="/etc/systemd/system/${SERVICE_NAME}.service"
sudo tee "$SERVICE_FILE" >/dev/null <<EOF
[Unit]
Description=ZS-X Personal MT5 EA Web Dashboard
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=${USER}
WorkingDirectory=${APP_DIR}
ExecStart=${NODE_BIN} ${APP_DIR}/server.js
Restart=always
RestartSec=3
Environment=NODE_ENV=production

[Install]
WantedBy=multi-user.target
EOF

sudo systemctl daemon-reload
sudo systemctl enable --now "$SERVICE_NAME"
echo ""
echo "[ZS-X] Service '$SERVICE_NAME' aktif dan auto-start saat VPS reboot!"
echo "Cek status : sudo systemctl status $SERVICE_NAME"
echo "Cek log    : journalctl -u $SERVICE_NAME -f"
