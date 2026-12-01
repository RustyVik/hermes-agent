#!/bin/sh
set -eu

secret_dir=/run/hermes-secrets
mkdir -p "$secret_dir"
chmod 700 "$secret_dir"

while [ ! -f "$secret_dir/READY" ]; do
  sleep 1
done

for name in KIMI_API_KEY OPENROUTER_API_KEY TELEGRAM_BOT_TOKEN GITHUB_TOKEN JIRA_API_TOKEN LM_API_KEY; do
  file="$secret_dir/$name"
  if [ ! -s "$file" ]; then
    echo "Missing runtime secret file for $name" >&2
    exit 1
  fi
  value=$(cat "$file")
  export "$name=$value"
  unset value
  done

# Wait for the HTTPS sidecar's local CA certificate, trust it in the container,
# and fail closed unless LM Studio requires the Hermes-only API token.
https_ready=0
for attempt in $(seq 1 90); do
  curl -k -sS --max-time 2 -o /dev/null https://localhost:1235/v1/models || true
  if [ -s /run/caddy-ca/root.crt ]; then
    https_ready=1
    break
  fi
  sleep 1
done
if [ "$https_ready" -ne 1 ]; then
  echo "HTTPS proxy CA was not available; refusing to start Hermes." >&2
  exit 1
fi
cp /run/caddy-ca/root.crt /usr/local/share/ca-certificates/hermes-lmstudio-local.crt
update-ca-certificates >/dev/null
export SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt

unauth_status=$(curl -sS --max-time 5 -o /dev/null -w '%{http_code}' https://localhost:1235/v1/models || true)
if [ "$unauth_status" != "401" ] && [ "$unauth_status" != "403" ]; then
  echo "LM Studio is not rejecting unauthenticated API access (HTTP ${unauth_status}); refusing to start Hermes." >&2
  exit 1
fi
auth_status=$(curl -sS --max-time 10 -o /dev/null -w '%{http_code}' \
  -H "Authorization: Bearer $LM_API_KEY" https://localhost:1235/v1/models || true)
if [ "$auth_status" != "200" ]; then
  echo "LM Studio rejected the Hermes API token (HTTP ${auth_status}); refusing to start Hermes." >&2
  exit 1
fi

# Mark this tmpfs generation initialized before removing the files. The host
# watcher uses this marker to reinject after a Docker container restart.
touch "$secret_dir/started"
chmod 600 "$secret_dir/started"
rm -f "$secret_dir/KIMI_API_KEY" \
      "$secret_dir/OPENROUTER_API_KEY" \
      "$secret_dir/TELEGRAM_BOT_TOKEN" \
      "$secret_dir/GITHUB_TOKEN" \
      "$secret_dir/JIRA_API_TOKEN" \
      "$secret_dir/LM_API_KEY" \
      "$secret_dir/READY"
rmdir "$secret_dir/.injecting" 2>/dev/null || true

exec "$@"
