#!/usr/bin/env bash
# Prompt for Gmail SMTP credentials, test them, save to .env, recreate Vaultwarden.
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "Run with: sudo bash $0"; exit 1; }
umask 077
cd /mnt/storage/vaultwarden
read -rp  "Gmail address to send from: " SMTP_USERNAME
read -rsp "Gmail app password (hidden): " SMTP_PASSWORD; echo
SMTP_USERNAME="${SMTP_USERNAME//[[:space:]]/}"
SMTP_PASSWORD="${SMTP_PASSWORD//[[:space:]]/}"
[[ "$SMTP_USERNAME" == *@*.* ]] || { echo "That is not an email address."; exit 1; }
[[ "$SMTP_PASSWORD" =~ ^[A-Za-z]{16}$ ]] || { echo "An app password is 16 letters. Nothing changed."; exit 1; }
export SMTP_USERNAME SMTP_PASSWORD
echo "Testing Gmail login..."
python3 -I - <<'PY' || { echo "Gmail login failed. Nothing changed."; exit 1; }
import os, smtplib, ssl, sys
try:
    with smtplib.SMTP("smtp.gmail.com", 587, timeout=20) as s:
        s.starttls(context=ssl.create_default_context())
        s.login(os.environ["SMTP_USERNAME"], os.environ["SMTP_PASSWORD"])
except Exception as e:
    sys.exit(f"{type(e).__name__}: {e}")
print("Login OK")
PY
cp -p .env .env.bak-smtp
tmp=$(mktemp .env.XXXXXX)
{ grep -vE '^SMTP_(USERNAME|PASSWORD)=' .env || true; } > "$tmp"
[ -z "$(tail -c1 "$tmp")" ] || echo >> "$tmp"
printf 'SMTP_USERNAME=%s\nSMTP_PASSWORD=%s\n' "$SMTP_USERNAME" "$SMTP_PASSWORD" >> "$tmp"
mv "$tmp" .env
docker compose up -d
for _ in $(seq 30); do
  st=$(docker inspect -f '{{.State.Health.Status}}' vaultwarden 2>/dev/null || true)
  [ "$st" = healthy ] && { echo "Vaultwarden is healthy with email enabled."; exit 0; }
  sleep 3
done
echo "Vaultwarden is not healthy yet. Check: docker logs vaultwarden"; exit 1
